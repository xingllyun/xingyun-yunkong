import Foundation
import Security
import SwiftUI

@MainActor
final class CertificateStore: ObservableObject {
    static let shared = CertificateStore()

    @Published private(set) var certificates: [CertificateRecord] = []

    private let directory: URL
    private let metadataURL: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        directory = support.appendingPathComponent("Certificates", isDirectory: true)
        metadataURL = directory.appendingPathComponent("certificates.json")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        load()
    }

    var defaultCertificate: CertificateRecord? {
        certificates.first(where: { $0.isDefault }) ?? certificates.first
    }

    func p12URL(for record: CertificateRecord) -> URL {
        directory.appendingPathComponent(record.p12FileName)
    }

    func profileURL(for record: CertificateRecord) -> URL {
        directory.appendingPathComponent(record.profileFileName)
    }

    func password(for record: CertificateRecord) -> String {
        Keychain.get("xy.cert.password.\(record.id)") ?? ""
    }

    /// 导入 .p12 + 密码 + .mobileprovision
    @discardableResult
    func importCertificate(p12URL: URL, password: String, profileURL: URL) throws -> CertificateRecord {
        let p12Access = p12URL.startAccessingSecurityScopedResource()
        defer { if p12Access { p12URL.stopAccessingSecurityScopedResource() } }
        let profileAccess = profileURL.startAccessingSecurityScopedResource()
        defer { if profileAccess { profileURL.stopAccessingSecurityScopedResource() } }

        let p12Data: Data
        let profileData: Data
        do {
            p12Data = try Data(contentsOf: p12URL)
            profileData = try Data(contentsOf: profileURL)
        } catch {
            throw CertificateParseError.invalidP12("无法读取所选文件")
        }
        let parsedCertificate = try CertificateParser.parseP12(data: p12Data, password: password)
        let parsedProfile = try CertificateParser.parseProfile(data: profileData)
        if !parsedCertificate.teamId.isEmpty, !parsedProfile.teamId.isEmpty,
           parsedCertificate.teamId != parsedProfile.teamId {
            throw CertificateParseError.teamMismatch(parsedCertificate.teamId, parsedProfile.teamId)
        }

        let id = UUID().uuidString
        let p12Name = "\(id).p12"
        let profileName = "\(id).mobileprovision"
        try p12Data.write(to: directory.appendingPathComponent(p12Name), options: [.atomic, .completeFileProtection])
        try profileData.write(to: directory.appendingPathComponent(profileName), options: [.atomic, .completeFileProtection])
        Keychain.set(password, for: "xy.cert.password.\(id)")

        let record = CertificateRecord(
            id: id,
            name: parsedCertificate.commonName,
            teamId: parsedCertificate.teamId.isEmpty ? parsedProfile.teamId : parsedCertificate.teamId,
            expiry: parsedCertificate.expiry,
            profileName: parsedProfile.name,
            profileTeamId: parsedProfile.teamId,
            appIdPattern: parsedProfile.appIdPattern,
            profileExpiry: parsedProfile.expiry,
            deviceCount: parsedProfile.deviceCount,
            getTaskAllow: parsedProfile.getTaskAllow,
            p12FileName: p12Name,
            profileFileName: profileName,
            isDefault: certificates.isEmpty,
            createdAt: Date()
        )
        certificates.append(record)
        save()
        return record
    }

    func delete(_ record: CertificateRecord) {
        try? FileManager.default.removeItem(at: p12URL(for: record))
        try? FileManager.default.removeItem(at: profileURL(for: record))
        Keychain.delete("xy.cert.password.\(record.id)")
        certificates.removeAll { $0.id == record.id }
        if record.isDefault, let first = certificates.first {
            certificates[0].isDefault = true
        }
        save()
    }

    func setDefault(_ record: CertificateRecord) {
        for index in certificates.indices {
            certificates[index].isDefault = certificates[index].id == record.id
        }
        save()
    }

    /// 本地检查 + 尝试 Apple 官方 OCSP / CRL 在线校验
    func validity(for record: CertificateRecord, bundleId: String? = nil) async -> CertificateValidity {
        let now = Date()
        let localStatus: String
        if !record.teamId.isEmpty, !record.profileTeamId.isEmpty, record.teamId != record.profileTeamId {
            localStatus = "Team ID 不匹配"
        } else if record.expiry < now || record.profileExpiry < now {
            localStatus = "已过期"
        } else if let bundleId = bundleId, !bundleId.isEmpty, !Self.profileMatches(pattern: record.appIdPattern, bundleId: bundleId) {
            localStatus = "描述文件不匹配"
        } else if record.expiry.timeIntervalSince(now) < 30 * 86400 || record.profileExpiry.timeIntervalSince(now) < 30 * 86400 {
            localStatus = "即将过期"
        } else {
            localStatus = "有效"
        }
        let onlineStatus = await onlineCheck(record)
        return CertificateValidity(localStatus: localStatus, onlineStatus: onlineStatus)
    }

    static func profileMatches(pattern: String, bundleId: String) -> Bool {
        if pattern == "*" || pattern.isEmpty { return true }
        if pattern.hasSuffix(".*") {
            let prefix = String(pattern.dropLast(2))
            return bundleId == prefix || bundleId.hasPrefix(prefix + ".")
        }
        return bundleId == pattern
    }

    private func onlineCheck(_ record: CertificateRecord) async -> String {
        guard let p12Data = try? Data(contentsOf: p12URL(for: record)) else {
            return "未完成在线校验：证书文件不可读"
        }
        guard let parsed = try? CertificateParser.parseP12(data: p12Data, password: password(for: record)) else {
            return "未完成在线校验：无法解析证书"
        }
        var trust: SecTrust?
        let policy = SecPolicyCreateRevocation(kSecRevocationOCSPMethod | kSecRevocationCRLMethod)
        let status = SecTrustCreateWithCertificates(parsed.certificate, policy, &trust)
        guard status == errSecSuccess, let trust = trust else {
            return "未完成在线校验：无法创建信任评估"
        }
        SecTrustSetNetworkFetchAllowed(trust, true)
        var error: CFError?
        if SecTrustEvaluateWithError(trust, &error) {
            return "已完成在线校验"
        }
        if let nsError = error as Error? {
            if (nsError as NSError).code == errSecCertificateRevoked {
                return "证书已被吊销"
            }
        }
        return "未完成在线校验：无法连接 Apple 官方服务器"
    }

    private func load() {
        guard let data = try? Data(contentsOf: metadataURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([CertificateRecord].self, from: data) {
            certificates = decoded
        }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(certificates) {
            try? data.write(to: metadataURL, options: [.atomic, .completeFileProtection])
        }
    }
}

@MainActor
final class SigningHistory: ObservableObject {
    static let shared = SigningHistory()

    @Published private(set) var records: [SignRecord] = []
    private let fileURL: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        fileURL = support.appendingPathComponent("SigningHistory.json")
        load()
    }

    func add(_ record: SignRecord) {
        records.insert(record, at: 0)
        if records.count > 50 {
            records = Array(records.prefix(50))
        }
        save()
    }

    func remove(_ record: SignRecord) {
        try? FileManager.default.removeItem(atPath: record.outputPath)
        records.removeAll { $0.id == record.id }
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([SignRecord].self, from: data) {
            records = decoded
        }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(records) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
