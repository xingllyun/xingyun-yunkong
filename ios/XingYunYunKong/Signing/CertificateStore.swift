import Foundation
import Security

struct ParsedCertificate {
    let commonName: String
    let teamId: String
    let expiry: Date
    let hasPrivateKey: Bool
    let certificate: SecCertificate
}

struct ParsedProfile {
    let name: String
    let teamId: String
    let appIdPattern: String
    let expiry: Date
    let deviceCount: Int
    let getTaskAllow: Bool

    /// 通配符或精确 App ID 是否匹配指定 Bundle ID
    func matches(bundleId: String) -> Bool {
        if appIdPattern == "*" || appIdPattern.isEmpty {
            return true
        }
        if appIdPattern.hasSuffix(".*") {
            let prefix = String(appIdPattern.dropLast(2))
            return bundleId == prefix || bundleId.hasPrefix(prefix + ".")
        }
        return bundleId == appIdPattern
    }
}

enum CertificateParseError: LocalizedError {
    case wrongPassword
    case invalidP12(String)
    case invalidProfile(String)
    case noIdentity
    case teamMismatch(String, String)

    var errorDescription: String? {
        switch self {
        case .wrongPassword: return "证书密码错误"
        case .invalidP12(let reason): return "p12 证书无效：\(reason)"
        case .invalidProfile(let reason): return "描述文件无效：\(reason)"
        case .noIdentity: return "p12 中不包含证书与私钥"
        case .teamMismatch(let certTeam, let profileTeam):
            return "证书 Team ID（\(certTeam)）与描述文件 Team ID（\(profileTeam)）不一致"
        }
    }
}

struct CertificateValidity {
    let localStatus: String
    let onlineStatus: String

    var summary: String { "\(localStatus)（\(onlineStatus)）" }
    var isValid: Bool { localStatus == "有效" || localStatus == "即将过期" }
}

enum CertificateParser {

    // MARK: - p12

    static func parseP12(data: Data, password: String) throws -> ParsedCertificate {
        let options = [kSecImportExportPassphrase as String: password] as CFDictionary
        var items: CFArray?
        let status = SecPKCS12Import(data as CFData, options, &items)
        if status == errSecAuthFailed || status == errSecPkcs12VerifyFailure {
            throw CertificateParseError.wrongPassword
        }
        guard status == errSecSuccess,
              let array = items as? [[String: Any]],
              let first = array.first,
              let identityRef = first[kSecImportItemIdentity as String] else {
            throw CertificateParseError.invalidP12("无法解析（错误码 \(status)）")
        }
        let identity = identityRef as! SecIdentity
        var certificateRef: SecCertificate?
        guard SecIdentityCopyCertificate(identity, &certificateRef) == errSecSuccess, let certificate = certificateRef else {
            throw CertificateParseError.noIdentity
        }
        let commonName = (SecCertificateCopySubjectSummary(certificate) as String?) ?? "未知证书"
        let der = SecCertificateCopyData(certificate) as Data
        let teamId = extractTeamId(fromDER: der) ?? ""
        let expiry = extractExpiry(fromDER: der) ?? Date.distantPast
        return ParsedCertificate(commonName: commonName, teamId: teamId, expiry: expiry, hasPrivateKey: true, certificate: certificate)
    }

    // MARK: - mobileprovision（CMS 签名包裹的 plist）

    static func parseProfile(data: Data) throws -> ParsedProfile {
        var decoderRef: CMSDecoder?
        guard CMSDecoderCreate(&decoderRef) == errSecSuccess, let decoder = decoderRef else {
            throw CertificateParseError.invalidProfile("无法创建 CMS 解码器")
        }
        let updateStatus = data.withUnsafeBytes { raw -> OSStatus in
            guard let base = raw.baseAddress else { return errSecParam }
            return CMSDecoderUpdateMessage(decoder, base, data.count)
        }
        guard updateStatus == errSecSuccess, CMSDecoderFinalizeMessage(decoder) == errSecSuccess else {
            throw CertificateParseError.invalidProfile("不是有效的 mobileprovision 文件")
        }
        var contentRef: CFData?
        guard CMSDecoderCopyContent(decoder, &contentRef) == errSecSuccess, let content = contentRef as Data? else {
            throw CertificateParseError.invalidProfile("无法读取描述文件内容")
        }
        guard let plist = try PropertyListSerialization.propertyList(from: content, options: [], format: nil) as? [String: Any] else {
            throw CertificateParseError.invalidProfile("描述文件内容无法解析")
        }
        let name = plist["Name"] as? String ?? "未命名描述文件"
        let teamId = (plist["TeamIdentifier"] as? [String])?.first ?? ""
        let expiry = plist["ExpirationDate"] as? Date ?? Date.distantPast
        let devices = plist["ProvisionedDevices"] as? [String] ?? []
        let entitlements = plist["Entitlements"] as? [String: Any] ?? [:]
        let applicationIdentifier = entitlements["application-identifier"] as? String ?? "*"
        let pattern: String
        if let dotIndex = applicationIdentifier.firstIndex(of: ".") {
            pattern = String(applicationIdentifier[applicationIdentifier.index(after: dotIndex)...])
        } else {
            pattern = applicationIdentifier
        }
        let getTaskAllow = entitlements["get-task-allow"] as? Bool ?? false
        return ParsedProfile(
            name: name, teamId: teamId, appIdPattern: pattern, expiry: expiry,
            deviceCount: devices.count, getTaskAllow: getTaskAllow
        )
    }

    // MARK: - DER 辅助解析

    /// 从证书 DER 中扫描 OU（2.5.4.11）字段，取形如 10 位大写字母数字的 Team ID
    private static func extractTeamId(fromDER der: Data) -> String? {
        let bytes = [UInt8](der)
        let pattern: [UInt8] = [0x06, 0x03, 0x55, 0x04, 0x0B]
        var candidates: [String] = []
        var index = 0
        while index + 5 < bytes.count {
            if bytes[index] == pattern[0], bytes[index + 1] == pattern[1], bytes[index + 2] == pattern[2],
               bytes[index + 3] == pattern[3], bytes[index + 4] == pattern[4] {
                var cursor = index + 5
                if cursor < bytes.count {
                    let tag = bytes[cursor]
                    if tag == 0x0C || tag == 0x13 || tag == 0x16 {
                        cursor += 1
                        if cursor < bytes.count {
                            let length = Int(bytes[cursor])
                            cursor += 1
                            if length > 0, cursor + length <= bytes.count {
                                let slice = bytes[cursor..<(cursor + length)]
                                if let text = String(bytes: slice, encoding: .utf8), !text.isEmpty {
                                    candidates.append(text)
                                }
                            }
                        }
                    }
                }
            }
            index += 1
        }
        if let team = candidates.first(where: { $0.count == 10 && $0.allSatisfy { $0.isUppercase || $0.isNumber } }) {
            return team
        }
        return candidates.first
    }

    /// 从证书 DER 中扫描 UTCTime / GeneralizedTime，取最晚时间作为 notAfter
    private static func extractExpiry(fromDER der: Data) -> Date? {
        let bytes = [UInt8](der)
        var dates: [Date] = []
        let utcFormatter = DateFormatter()
        utcFormatter.locale = Locale(identifier: "en_US_POSIX")
        utcFormatter.timeZone = TimeZone(secondsFromGMT: 0)
        utcFormatter.dateFormat = "yyMMddHHmmss'Z'"
        let generalizedFormatter = DateFormatter()
        generalizedFormatter.locale = Locale(identifier: "en_US_POSIX")
        generalizedFormatter.timeZone = TimeZone(secondsFromGMT: 0)
        generalizedFormatter.dateFormat = "yyyyMMddHHmmss'Z'"

        var index = 0
        while index + 15 < bytes.count {
            if bytes[index] == 0x17, bytes[index + 1] == 0x0D, bytes[index + 14] == 0x5A {
                let slice = bytes[(index + 2)..<(index + 14)]
                if let text = String(bytes: slice, encoding: .ascii), let date = utcFormatter.date(from: text) {
                    dates.append(date)
                }
                index += 15
                continue
            }
            if bytes[index] == 0x18, bytes[index + 1] == 0x0F, bytes[index + 16] == 0x5A {
                let slice = bytes[(index + 2)..<(index + 16)]
                if let text = String(bytes: slice, encoding: .ascii), let date = generalizedFormatter.date(from: text) {
                    dates.append(date)
                }
                index += 17
                continue
            }
            index += 1
        }
        return dates.max()
    }
}
