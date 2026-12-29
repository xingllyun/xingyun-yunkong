import Foundation
import ZIPFoundation

struct IPAInfo {
    let bundleId: String
    let name: String
    let version: String
    let build: String
    let executableName: String
    let appDirectoryName: String
    let iconData: Data?
}

/// 解析 IPA 的 Info.plist 与应用图标（只读 ZIP 中需要的条目，不整体解压）
enum IPAInspector {
    private static var cache: [String: IPAInfo] = [:]

    static func inspect(ipaURL: URL) throws -> IPAInfo {
        let archive: Archive
        do {
            archive = try Archive(url: ipaURL, accessMode: .read)
        } catch {
            throw InjectionError.invalidIPA("无法打开 ZIP，文件可能已损坏")
        }
        guard let infoEntry = archive.first(where: { entry in
            entry.path.hasPrefix("Payload/") && entry.path.hasSuffix(".app/Info.plist")
                && entry.path.split(separator: "/").count == 3
        }) else {
            throw InjectionError.invalidIPA("缺少 Payload/*.app/Info.plist")
        }
        let appDirectoryName = String(infoEntry.path.split(separator: "/")[1])
        var plistData = Data()
        _ = try archive.extract(infoEntry, bufferSize: 64 * 1024, skipCRC32: true) { chunk in
            plistData.append(chunk)
        }
        guard let plist = try PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any] else {
            throw InjectionError.invalidIPA("Info.plist 无法解析")
        }
        let bundleId = plist["CFBundleIdentifier"] as? String ?? ""
        let executable = plist["CFBundleExecutable"] as? String ?? ""
        guard !bundleId.isEmpty, !executable.isEmpty else {
            throw InjectionError.invalidIPA("Info.plist 缺少 Bundle ID 或可执行文件名")
        }
        let name = (plist["CFBundleDisplayName"] as? String)
            ?? (plist["CFBundleName"] as? String)
            ?? bundleId
        let version = plist["CFBundleShortVersionString"] as? String ?? ""
        let build = "\(plist["CFBundleVersion"] ?? "")"

        // 选择体积最大的 AppIcon 图标
        let prefix = "Payload/\(appDirectoryName)/"
        let iconEntries = archive.filter { entry in
            guard entry.path.hasPrefix(prefix), entry.path.lowercased().hasSuffix(".png") else { return false }
            let lower = entry.path.lowercased()
            return lower.contains("appicon") || lower.contains("/icon")
        }.sorted { $0.uncompressedSize > $1.uncompressedSize }
        var iconData: Data?
        if let iconEntry = iconEntries.first, iconEntry.uncompressedSize <= 2 * 1024 * 1024 {
            var data = Data()
            _ = try? archive.extract(iconEntry, bufferSize: 64 * 1024, skipCRC32: true) { chunk in
                data.append(chunk)
            }
            if !data.isEmpty { iconData = data }
        }

        return IPAInfo(
            bundleId: bundleId, name: name, version: version, build: build,
            executableName: executable, appDirectoryName: appDirectoryName, iconData: iconData
        )
    }

    /// 提取主程序可执行文件数据（用于加密 / 架构 / 签名检查）
    static func mainExecutableData(ipaURL: URL) throws -> (data: Data, info: IPAInfo) {
        let info = try inspect(ipaURL: ipaURL)
        let archive: Archive
        do { archive = try Archive(url: ipaURL, accessMode: .read) } catch { throw InjectionError.invalidIPA("无法打开 ZIP") }
        guard let entry = archive.first(where: { $0.path == "Payload/\(info.appDirectoryName)/\(info.executableName)" }) else {
            throw InjectionError.missingExecutable
        }
        var data = Data()
        _ = try archive.extract(entry, bufferSize: 256 * 1024, skipCRC32: true) { data.append($0) }
        return (data, info)
    }

    /// 读取已解压到本地的 Info.plist
    static func parse(plistURL: URL, appDirectoryName: String) throws -> IPAInfo {
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            throw InjectionError.invalidIPA("Info.plist 无法解析")
        }
        let bundleId = plist["CFBundleIdentifier"] as? String ?? ""
        let executable = plist["CFBundleExecutable"] as? String ?? ""
        guard !bundleId.isEmpty, !executable.isEmpty else {
            throw InjectionError.invalidIPA("Info.plist 缺少 Bundle ID 或可执行文件名")
        }
        let name = (plist["CFBundleDisplayName"] as? String)
            ?? (plist["CFBundleName"] as? String)
            ?? bundleId
        let version = plist["CFBundleShortVersionString"] as? String ?? ""
        let build = "\(plist["CFBundleVersion"] ?? "")"
        return IPAInfo(
            bundleId: bundleId, name: name, version: version, build: build,
            executableName: executable, appDirectoryName: appDirectoryName, iconData: nil
        )
    }

    /// 本地缓存的 IPA 元信息（用于服务器不可用时展示本地应用）
    static func cachedInfo(for ipaPath: String) -> IPAInfo? {
        if let cached = cache[ipaPath] {
            return cached
        }
        guard !ipaPath.isEmpty, FileManager.default.fileExists(atPath: ipaPath) else { return nil }
        if let info = try? inspect(ipaURL: URL(fileURLWithPath: ipaPath)) {
            cache[ipaPath] = info
            return info
        }
        return nil
    }
}
