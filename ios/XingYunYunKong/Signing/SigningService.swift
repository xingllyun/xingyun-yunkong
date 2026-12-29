import Foundation
import ZIPFoundation

enum SigningError: LocalizedError {
    case profileMismatch(String, String)
    case encrypted
    case notArm64
    case zsignFailed(String)
    case validationFailed(String)
    case remoteNotConfigured
    case remoteFailed(String)
    case ioFailed(String)

    var errorDescription: String? {
        switch self {
        case .profileMismatch(let pattern, let bundleId):
            return "描述文件（\(pattern)）与目标 Bundle ID（\(bundleId)）不匹配"
        case .encrypted:
            return "IPA 已加密，无法签名"
        case .notArm64:
            return "仅支持 arm64 架构"
        case .zsignFailed(let reason):
            return "本地签名失败：\(reason)"
        case .validationFailed(let reason):
            return "签名结果校验失败：\(reason)"
        case .remoteNotConfigured:
            return "远程签名未配置或未开启"
        case .remoteFailed(let reason):
            return "远程签名失败：\(reason)"
        case .ioFailed(let reason):
            return "文件处理失败：\(reason)"
        }
    }
}

@MainActor
final class SigningService {
    static let shared = SigningService()

    var exportsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Exports", isDirectory: true)
    }

    // MARK: - 本地签名（ZSign）

    func signLocal(ipaURL: URL, certificate: CertificateRecord, bundleId: String?, displayName: String?, version: String?, build: String?) async throws -> URL {
        let trimmedBundleId = bundleId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedDisplayName = displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedVersion = version?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedBuild = build?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        // 先处理 Build 号（ZSign 的 SignFolder 不支持单独修改 CFBundleVersion，先写回 Info.plist）
        let sourceURL: URL
        if !trimmedBuild.isEmpty {
            sourceURL = try Self.prepareIPAWithBuildNumber(ipaURL: ipaURL, build: trimmedBuild)
        } else {
            sourceURL = ipaURL
        }

        let (executable, info) = try IPAInspector.mainExecutableData(ipaURL: sourceURL)
        let macho = try MachOInjector.inspect(executable: executable)
        if macho.isEncrypted { throw SigningError.encrypted }
        if !macho.isArm64 { throw SigningError.notArm64 }

        let targetBundleId = trimmedBundleId.isEmpty ? info.bundleId : trimmedBundleId
        guard CertificateStore.profileMatches(pattern: certificate.appIdPattern, bundleId: targetBundleId) else {
            throw SigningError.profileMismatch(certificate.appIdPattern, targetBundleId)
        }
        let validity = await CertificateStore.shared.validity(for: certificate, bundleId: targetBundleId)
        guard validity.isValid else {
            throw SigningError.validationFailed("证书状态：\(validity.summary)")
        }

        let store = CertificateStore.shared
        try FileManager.default.createDirectory(at: exportsDirectory, withIntermediateDirectories: true)
        let baseName = ipaURL.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "-injected-unsigned", with: "")
        let outputURL = exportsDirectory.appendingPathComponent("\(baseName)-signed.ipa")
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        let ok: Bool
        do {
            // ObjC 的 NSError ** 参数会被 Swift 自动导入为 throws，调用时不再传 error:
            ok = try ZSignBridge.signIPA(
                ipaPath: sourceURL.path,
                outputPath: outputURL.path,
                p12Path: store.p12URL(for: certificate).path,
                p12Password: store.password(for: certificate),
                provisionPath: store.profileURL(for: certificate).path,
                bundleId: trimmedBundleId.isEmpty ? nil : trimmedBundleId,
                displayName: trimmedDisplayName.isEmpty ? nil : trimmedDisplayName,
                version: trimmedVersion.isEmpty ? nil : trimmedVersion,
                build: nil
            )
        } catch {
            throw SigningError.zsignFailed(error.localizedDescription)
        }
        if !ok {
            throw SigningError.zsignFailed("未知错误")
        }
        try Self.validateSignedIPA(outputURL)
        return outputURL
    }

    /// 输出校验：CodeResources、embedded.mobileprovision、LC_CODE_SIGNATURE
    static func validateSignedIPA(_ url: URL) throws {
        let archive: Archive
        do { archive = try Archive(url: url, accessMode: .read) } catch { throw SigningError.validationFailed("输出 IPA 无法打开") }
        guard let infoEntry = archive.first(where: {
            $0.path.hasPrefix("Payload/") && $0.path.hasSuffix(".app/Info.plist") && $0.path.split(separator: "/").count == 3
        }) else {
            throw SigningError.validationFailed("缺少 Info.plist")
        }
        let appPath = infoEntry.path.replacingOccurrences(of: "/Info.plist", with: "")
        guard archive.contains(where: { $0.path == "\(appPath)/_CodeSignature/CodeResources" }) else {
            throw SigningError.validationFailed("缺少 _CodeSignature/CodeResources")
        }
        guard archive.contains(where: { $0.path == "\(appPath)/embedded.mobileprovision" }) else {
            throw SigningError.validationFailed("缺少 embedded.mobileprovision")
        }
        let (executable, _) = try IPAInspector.mainExecutableData(ipaURL: url)
        guard MachOInjector.hasCodeSignature(executable) else {
            throw SigningError.validationFailed("主程序缺少 LC_CODE_SIGNATURE")
        }
    }

    // MARK: - 预修改 Build 号

    private static func prepareIPAWithBuildNumber(ipaURL: URL, build: String) throws -> URL {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory.appendingPathComponent("xy-sign-\(UUID().uuidString)", isDirectory: true)
        let input = root.appendingPathComponent("in", isDirectory: true)
        try fileManager.createDirectory(at: input, withIntermediateDirectories: true)

        let archive: Archive
        do { archive = try Archive(url: ipaURL, accessMode: .read) } catch { throw SigningError.ioFailed("无法打开 IPA") }
        for entry in archive {
            let destination = input.appendingPathComponent(entry.path)
            switch entry.type {
            case .directory:
                try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
            case .file:
                try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                _ = try archive.extract(entry, to: destination)
            default:
                break
            }
        }
        guard let plistEntry = archive.first(where: {
            $0.path.hasPrefix("Payload/") && $0.path.hasSuffix(".app/Info.plist") && $0.path.split(separator: "/").count == 3
        }) else {
            throw SigningError.ioFailed("缺少 Info.plist")
        }
        let plistURL = input.appendingPathComponent(plistEntry.path)
        let plistData = try Data(contentsOf: plistURL)
        guard var plist = try PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any] else {
            throw SigningError.ioFailed("Info.plist 无法解析")
        }
        plist["CFBundleVersion"] = build
        let updated = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        try updated.write(to: plistURL, options: .atomic)

        let output = root.appendingPathComponent("prepared.ipa")
        let outputArchive: Archive
        do { outputArchive = try Archive(url: output, accessMode: .create) } catch { throw SigningError.ioFailed("无法创建临时 IPA") }
        var files: [URL] = []
        if let enumerator = fileManager.enumerator(at: input, includingPropertiesForKeys: [.isRegularFileKey]) {
            for case let file as URL in enumerator {
                if (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
                    files.append(file)
                }
            }
        }
        for file in files.sorted(by: { $0.path < $1.path }) {
            let relative = String(file.path.dropFirst(input.path.count + 1))
            try outputArchive.addEntry(with: relative, relativeTo: input, compressionMethod: .deflate)
        }
        return output
    }

    // MARK: - 远程签名 API

    func testRemote(baseUrl: String, apiKey: String, timeout: Double) async -> String? {
        var trimmed = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard let url = URL(string: trimmed + "/health") else { return "API 地址格式不正确" }
        var request = URLRequest(url: url)
        request.timeoutInterval = max(5, timeout)
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return "响应异常" }
            if http.statusCode == 401 || http.statusCode == 403 { return "API Key 无效" }
            guard http.statusCode == 200 else { return "服务返回状态码 \(http.statusCode)" }
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let code = json["code"] as? Int, code == 0 {
                return nil
            }
            return "响应格式不正确"
        } catch {
            return "连接失败：\(error.localizedDescription)"
        }
    }

    func signRemote(ipaURL: URL, baseUrl: String, apiKey: String, timeout: Double, bundleId: String, version: String, build: String) async throws -> URL {
        var trimmed = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard !trimmed.isEmpty, let url = URL(string: trimmed + "/sign") else {
            throw SigningError.remoteFailed("API 地址格式不正确")
        }
        let boundary = "----XYRemoteSign\(UUID().uuidString)"
        var body = Data()
        func appendField(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append(value.data(using: .utf8)!)
            body.append("\r\n".data(using: .utf8)!)
        }
        appendField("bundle_id", bundleId)
        appendField("version", version)
        appendField("build", build)
        let ipaData = try Data(contentsOf: ipaURL)
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"ipa\"; filename=\"\(ipaURL.lastPathComponent)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: application/octet-stream\r\n\r\n".data(using: .utf8)!)
        body.append(ipaData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = max(30, timeout)
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = body

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw SigningError.remoteFailed("上传失败：\(error.localizedDescription)")
        }
        guard let http = response as? HTTPURLResponse else { throw SigningError.remoteFailed("响应异常") }
        guard http.statusCode == 200 else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String
            throw SigningError.remoteFailed(message ?? "服务返回状态码 \(http.statusCode)")
        }

        let contentType = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        try FileManager.default.createDirectory(at: exportsDirectory, withIntermediateDirectories: true)
        let baseName = ipaURL.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "-injected-unsigned", with: "")
        let outputURL = exportsDirectory.appendingPathComponent("\(baseName)-signed.ipa")

        if contentType.contains("json") {
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let code = json["code"] as? Int, code == 0,
                  let payload = json["data"] as? [String: Any],
                  let downloadString = payload["download_url"] as? String,
                  let downloadURL = URL(string: downloadString) else {
                throw SigningError.remoteFailed("返回数据缺少 download_url")
            }
            let (fileData, fileResponse) = try await URLSession.shared.data(from: downloadURL)
            guard let fileHttp = fileResponse as? HTTPURLResponse, fileHttp.statusCode == 200 else {
                throw SigningError.remoteFailed("下载签名结果失败")
            }
            try fileData.write(to: outputURL, options: .atomic)
        } else {
            try data.write(to: outputURL, options: .atomic)
        }
        try Self.validateSignedIPA(outputURL)
        return outputURL
    }
}
