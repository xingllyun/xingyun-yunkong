import Foundation
import ZIPFoundation

struct InjectResult {
    let outputURL: URL
    let info: IPAInfo
    let dylibSize: Int
}

/// IPA 强加载注入器：解压 → 注入 LC_LOAD_DYLIB → 写入 dylib 与 config.json → 清理签名 → 重新打包 → 校验
enum IPAInjector {
    static let dylibName = "CloudInject.dylib"

    /// 校验内置 dylib 是否为 Mach-O（避免占位文件或空文件被打进 IPA）
    static func looksLikeMachO(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        let magic = data.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let valid: [UInt32] = [
            0xFEEDFACF, 0xCFFAEDFE, 0xFEEDFACE, 0xCEFAEDFE,
            0xCAFEBABE, 0xBEBAFECA, 0xCAFEBABF, 0xBFBAFECA,
        ]
        return valid.contains(magic)
    }

    static func inject(
        ipaURL: URL,
        bundleId: String,
        version: String,
        build: String,
        channel: String,
        apiBaseURL: String,
        outputDirectory: URL? = nil,
        dylibData overrideDylib: Data? = nil
    ) throws -> InjectResult {
        let fileManager = FileManager.default
        let dylibData: Data
        if let overrideDylib = overrideDylib {
            dylibData = overrideDylib
        } else if let resource = Bundle.main.url(forResource: "CloudInject.dylib", withExtension: "bin"),
                  let data = try? Data(contentsOf: resource),
                  data.count > 4096, Self.looksLikeMachO(data) {
            dylibData = data
        } else {
            throw InjectionError.missingDylib
        }

        let workRoot = fileManager.temporaryDirectory.appendingPathComponent("xy-inject-\(UUID().uuidString)", isDirectory: true)
        let inputDirectory = workRoot.appendingPathComponent("in", isDirectory: true)
        try fileManager.createDirectory(at: inputDirectory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: workRoot) }

        // 1. 解压 IPA
        let archive: Archive
        do {
            archive = try Archive(url: ipaURL, accessMode: .read)
        } catch {
            throw InjectionError.invalidIPA("无法打开 ZIP，文件可能已损坏")
        }
        for entry in archive {
            let path = entry.path
            guard !path.hasPrefix("/"), !path.contains("..") else {
                throw InjectionError.invalidIPA("压缩包包含非法路径")
            }
            let destination = inputDirectory.appendingPathComponent(path)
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

        // 2. 定位 Payload/xxx.app
        let payloadDirectory = inputDirectory.appendingPathComponent("Payload", isDirectory: true)
        let appDirectories = (try? fileManager.contentsOfDirectory(at: payloadDirectory, includingPropertiesForKeys: nil))?
            .filter { $0.pathExtension == "app" } ?? []
        guard let appDirectory = appDirectories.first else {
            throw InjectionError.invalidIPA("缺少 Payload/*.app 目录")
        }
        let appDirectoryName = appDirectory.lastPathComponent

        // 3. 解析 Info.plist
        let info = try IPAInspector.parse(
            plistURL: appDirectory.appendingPathComponent("Info.plist"),
            appDirectoryName: appDirectoryName
        )

        // 4. 注入 Mach-O
        let executableURL = appDirectory.appendingPathComponent(info.executableName)
        guard fileManager.fileExists(atPath: executableURL.path) else {
            throw InjectionError.missingExecutable
        }
        let originalExecutable = try Data(contentsOf: executableURL)
        let injectedExecutable = try MachOInjector.inject(executable: originalExecutable)
        try injectedExecutable.write(to: executableURL, options: .atomic)

        // 5. 写入 dylib
        let frameworksDirectory = appDirectory.appendingPathComponent("Frameworks", isDirectory: true)
        try fileManager.createDirectory(at: frameworksDirectory, withIntermediateDirectories: true)
        let dylibURL = frameworksDirectory.appendingPathComponent(dylibName)
        try dylibData.write(to: dylibURL, options: .atomic)

        // 6. 写入 config.json
        let config: [String: Any] = [
            "apiBaseUrl": apiBaseURL,
            "channel": channel.isEmpty ? "default" : channel,
            "requestTimeout": 4,
        ]
        let configData = try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys])
        try configData.write(to: appDirectory.appendingPathComponent("config.json"), options: .atomic)

        // 7. 清理签名信息
        let codeSignature = appDirectory.appendingPathComponent("_CodeSignature", isDirectory: true)
        if fileManager.fileExists(atPath: codeSignature.path) {
            try fileManager.removeItem(at: codeSignature)
        }
        let profile = appDirectory.appendingPathComponent("embedded.mobileprovision")
        if fileManager.fileExists(atPath: profile.path) {
            try fileManager.removeItem(at: profile)
        }

        // 8. 重新打包（根目录为 Payload/）
        let exports = outputDirectory ?? fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Exports", isDirectory: true)
        try fileManager.createDirectory(at: exports, withIntermediateDirectories: true)
        let baseName = ipaURL.deletingPathExtension().lastPathComponent
        let outputURL = exports.appendingPathComponent("\(baseName)-injected-unsigned.ipa")
        if fileManager.fileExists(atPath: outputURL.path) {
            try fileManager.removeItem(at: outputURL)
        }
        let outputArchive: Archive
        do {
            outputArchive = try Archive(url: outputURL, accessMode: .create)
        } catch {
            throw InjectionError.zipError("无法创建输出压缩包")
        }

        var files: [URL] = []
        if let enumerator = fileManager.enumerator(at: inputDirectory, includingPropertiesForKeys: [.isRegularFileKey]) {
            for case let url as URL in enumerator {
                let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
                if values?.isRegularFile == true {
                    files.append(url)
                }
            }
        }
        for file in files.sorted(by: { $0.path < $1.path }) {
            let relative = String(file.path.dropFirst(inputDirectory.path.count + 1))
            guard relative.hasPrefix("Payload/") else { continue }
            try outputArchive.addEntry(with: relative, relativeTo: inputDirectory, compressionMethod: .deflate)
        }

        // 9. 校验输出
        try validate(ipaURL: outputURL, expectedBundleId: info.bundleId)

        return InjectResult(outputURL: outputURL, info: info, dylibSize: dylibData.count)
    }

    /// 校验：ZIP 可打开、主程序含 LC_LOAD_DYLIB、dylib 存在、config.json 可解析
    static func validate(ipaURL: URL, expectedBundleId: String) throws {
        let archive: Archive
        do {
            archive = try Archive(url: ipaURL, accessMode: .read)
        } catch {
            throw InjectionError.zipError("输出 IPA 无法打开")
        }
        guard let infoEntry = archive.first(where: {
            $0.path.hasPrefix("Payload/") && $0.path.hasSuffix(".app/Info.plist") && $0.path.split(separator: "/").count == 3
        }) else {
            throw InjectionError.invalidIPA("输出包缺少 Info.plist")
        }
        let appPath = infoEntry.path.replacingOccurrences(of: "/Info.plist", with: "")
        var plistData = Data()
        _ = try archive.extract(infoEntry, bufferSize: 64 * 1024, skipCRC32: true) { plistData.append($0) }
        guard let plist = try PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any],
              let executable = plist["CFBundleExecutable"] as? String,
              let bundleId = plist["CFBundleIdentifier"] as? String else {
            throw InjectionError.invalidIPA("输出包 Info.plist 无法解析")
        }
        guard bundleId == expectedBundleId else {
            throw InjectionError.invalidIPA("Bundle ID 不一致")
        }

        guard let executableEntry = archive.first(where: { $0.path == "\(appPath)/\(executable)" }) else {
            throw InjectionError.missingExecutable
        }
        var executableData = Data()
        _ = try archive.extract(executableEntry, bufferSize: 256 * 1024, skipCRC32: true) { executableData.append($0) }
        let info = try MachOInjector.inspect(executable: executableData)
        guard info.hasInjectedDylib else {
            throw InjectionError.invalidIPA("主程序缺少 LC_LOAD_DYLIB")
        }
        guard archive.contains(where: { $0.path == "\(appPath)/Frameworks/\(dylibName)" }) else {
            throw InjectionError.invalidIPA("缺少 CloudInject.dylib")
        }
        guard let configEntry = archive.first(where: { $0.path == "\(appPath)/config.json" }) else {
            throw InjectionError.invalidIPA("缺少 config.json")
        }
        var configData = Data()
        _ = try archive.extract(configEntry, bufferSize: 16 * 1024, skipCRC32: true) { configData.append($0) }
        guard (try? JSONSerialization.jsonObject(with: configData)) as? [String: Any] != nil else {
            throw InjectionError.invalidIPA("config.json 无法解析")
        }
    }
}
