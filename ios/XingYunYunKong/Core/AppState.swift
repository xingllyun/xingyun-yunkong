import Foundation
import SwiftUI
import Combine

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let isError: Bool
}

@MainActor
final class AppState: ObservableObject {
    @Published var user: User?
    @Published var apps: [AppItem] = []
    @Published var localApps: [String: LocalApp] = [:]
    @Published var isLoading = false
    @Published var isLoggedIn = false
    @Published var toast: ToastMessage?
    @Published var statsDate: String = ""
    @Published var injectingBundleId: String?

    private var cancellables = Set<AnyCancellable>()
    private let localAppsURL: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        localAppsURL = support.appendingPathComponent("LocalApps.json")
        isLoggedIn = Keychain.get("xy.userToken") != nil
        loadLocalApps()
        NotificationCenter.default.publisher(for: .unauthorized)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.handleUnauthorized()
            }
            .store(in: &cancellables)
    }

    // MARK: - 登录态

    func bootstrap() async {
        guard Keychain.get("xy.userToken") != nil else {
            isLoggedIn = false
            return
        }
        do {
            let payload = try await APIClient.shared.me()
            user = payload.user
            isLoggedIn = true
            await loadApps()
        } catch {
            // 401 会触发 unauthorized 通知；其他错误保留本地登录态
            if let apiError = error as? APIError, apiError.statusCode == 401 {
                handleUnauthorized()
            }
        }
    }

    func login(email: String, password: String) async throws {
        let payload = try await APIClient.shared.login(email: email, password: password)
        Keychain.set(payload.token, for: "xy.userToken")
        user = payload.user
        isLoggedIn = true
        await loadApps()
    }

    func register(email: String, code: String, password: String) async throws {
        let payload = try await APIClient.shared.register(email: email, code: code, password: password)
        Keychain.set(payload.token, for: "xy.userToken")
        user = payload.user
        isLoggedIn = true
        await loadApps()
    }

    func logout() async {
        _ = try? await APIClient.shared.logout()
        Keychain.delete("xy.userToken")
        user = nil
        apps = []
        isLoggedIn = false
    }

    private func handleUnauthorized() {
        Keychain.delete("xy.userToken")
        user = nil
        apps = []
        isLoggedIn = false
        showToast("登录已过期，请重新登录", error: true)
    }

    // MARK: - 提示

    func showToast(_ text: String, error: Bool = false) {
        let message = ToastMessage(text: text, isError: error)
        toast = message
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            if self?.toast?.id == message.id {
                self?.toast = nil
            }
        }
    }

    // MARK: - 应用列表

    func loadApps() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let payload = try await APIClient.shared.fetchStatsApps()
            statsDate = payload.date ?? ""
            mergeServerApps(payload.list)
        } catch {
            // 同步失败时仍展示本地已导入应用
            mergeServerApps([])
            if (error as? APIError)?.statusCode != 401 {
                showToast("同步失败：\((error as? APIError)?.message ?? error.localizedDescription)", error: true)
            }
        }
    }

    private func mergeServerApps(_ serverApps: [AppItem]) {
        var merged: [AppItem] = []
        var seen = Set<String>()
        for var app in serverApps {
            if let local = localApps[app.bundleId] {
                app.announcementEnabled = app.announcementEnabled || (local.announcement != nil)
            }
            merged.append(app)
            seen.insert(app.bundleId)
        }
        // 本地已导入但服务器尚无记录的应用
        for (bundleId, local) in localApps where !seen.contains(bundleId) {
            let fallback = IPAInspector.cachedInfo(for: local.ipaPath)
            merged.append(AppItem(
                id: 0, bundleId: bundleId, name: fallback?.name ?? bundleId,
                version: fallback?.version ?? "", build: fallback?.build ?? "", channel: "default",
                announcementEnabled: local.announcement != nil, updateEnabled: local.update != nil,
                statsEnabled: true, todayUsers: nil
            ))
        }
        apps = merged.sorted { ($0.todayUsers ?? 0, $0.name) > ($1.todayUsers ?? 0, $1.name) }
    }

    func app(for bundleId: String) -> AppItem? {
        apps.first { $0.bundleId == bundleId }
    }

    // MARK: - 导入 IPA

    func importIPA(from url: URL) async throws -> AppItem {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        let parsed = try IPAInspector.inspect(ipaURL: url)
        let fileManager = FileManager.default
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let ipaDirectory = support.appendingPathComponent("IPAs", isDirectory: true)
        try fileManager.createDirectory(at: ipaDirectory, withIntermediateDirectories: true)
        let destination = ipaDirectory.appendingPathComponent("\(parsed.bundleId)-\(parsed.version).ipa")
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.copyItem(at: url, to: destination)

        var iconPath: String?
        if let iconData = parsed.iconData {
            iconPath = try? saveIcon(iconData, bundleId: parsed.bundleId)
        }

        var app = AppItem(
            id: 0, bundleId: parsed.bundleId, name: parsed.name, version: parsed.version,
            build: parsed.build, channel: "default", iconUrl: "", remark: "",
            announcementEnabled: false, updateEnabled: false, statsEnabled: true, todayUsers: nil
        )
        app = await ensureServerApp(app)

        var local = localApps[app.bundleId] ?? LocalApp(bundleId: app.bundleId, ipaPath: destination.path, injectedPath: nil, iconPath: nil, announcement: nil, update: nil, updatedAt: Date())
        local.ipaPath = destination.path
        if let iconPath = iconPath { local.iconPath = iconPath }
        local.updatedAt = Date()
        localApps[app.bundleId] = local
        saveLocalApps()
        await loadApps()
        return app
    }

    private func saveIcon(_ data: Data, bundleId: String) throws -> String {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let iconDirectory = support.appendingPathComponent("Icons", isDirectory: true)
        try FileManager.default.createDirectory(at: iconDirectory, withIntermediateDirectories: true)
        let url = iconDirectory.appendingPathComponent("\(bundleId).png")
        try data.write(to: url, options: .atomic)
        return url.path
    }

    private func ensureServerApp(_ app: AppItem) async -> AppItem {
        if app.id > 0 { return app }
        if let existing = apps.first(where: { $0.bundleId == app.bundleId && $0.id > 0 }) {
            var merged = app
            merged.id = existing.id
            return merged
        }
        do {
            let created = try await APIClient.shared.createApp(app)
            var merged = app
            merged.id = created.id
            return merged
        } catch {
            return app
        }
    }

    func updateApp(_ app: AppItem) async {
        var updated = app
        if updated.id == 0 {
            updated = await ensureServerApp(updated)
        }
        if let index = apps.firstIndex(where: { $0.bundleId == updated.bundleId }) {
            apps[index] = updated
        }
        guard updated.id > 0 else {
            showToast("同步失败，已保存本地", error: true)
            return
        }
        do {
            _ = try await APIClient.shared.updateApp(id: updated.id, app: updated)
            showToast("已保存")
        } catch {
            showToast("同步失败，已保存本地", error: true)
        }
    }

    /// 手动新建应用：写入列表并尝试同步到服务器
    func addApp(_ app: AppItem) async {
        let created = await ensureServerApp(app)
        if let index = apps.firstIndex(where: { $0.bundleId == created.bundleId }) {
            apps[index] = created
        } else {
            apps.insert(created, at: 0)
        }
        if created.id > 0 {
            showToast("已保存")
        } else {
            showToast("同步失败，已保存本地", error: true)
        }
    }

    // MARK: - 注入

    /// 注入强加载 CloudInject.dylib 并导出未签名 IPA 到 Documents/Exports
    func inject(app: AppItem) async throws -> URL {
        injectingBundleId = app.bundleId
        defer { injectingBundleId = nil }
        guard let local = localApps[app.bundleId], !local.ipaPath.isEmpty,
              FileManager.default.fileExists(atPath: local.ipaPath) else {
            throw InjectionError.invalidIPA("未找到本地 IPA，请先通过主页导入 IPA 文件")
        }
        let ipaURL = URL(fileURLWithPath: local.ipaPath)
        let channel = app.channel.isEmpty ? "default" : app.channel
        let apiBase = APIClient.shared.serverURL + "/api"
        let bundleId = app.bundleId
        let version = app.version
        let build = app.build
        let outputURL = try await Task.detached(priority: .userInitiated) {
            try IPAInjector.inject(
                ipaURL: ipaURL, bundleId: bundleId, version: version, build: build,
                channel: channel, apiBaseURL: apiBase
            ).outputURL
        }.value
        if var updated = localApps[app.bundleId] {
            updated.injectedPath = outputURL.path
            updated.updatedAt = Date()
            localApps[app.bundleId] = updated
            saveLocalApps()
        }
        return outputURL
    }

    func deleteApp(_ app: AppItem) async {
        if app.id > 0 {
            _ = try? await APIClient.shared.deleteApp(id: app.id)
        }
        if let local = localApps[app.bundleId] {
            try? FileManager.default.removeItem(atPath: local.ipaPath)
            if let injected = local.injectedPath {
                try? FileManager.default.removeItem(atPath: injected)
            }
        }
        localApps.removeValue(forKey: app.bundleId)
        saveLocalApps()
        apps.removeAll { $0.bundleId == app.bundleId }
    }

    // MARK: - 公告 / 升级配置

    func announcement(for app: AppItem) -> AnnouncementConfig {
        if let local = localApps[app.bundleId]?.announcement {
            return local
        }
        return AnnouncementConfig.sample(appId: app.id)
    }

    @discardableResult
    func saveAnnouncement(_ config: AnnouncementConfig, for app: AppItem) async -> Bool {
        var updated = config
        updated.appId = app.id
        var synced = true
        do {
            let result = try await APIClient.shared.saveAnnouncement(updated)
            updated.id = result.id
        } catch {
            synced = false
        }
        if var local = localApps[app.bundleId] {
            local.announcement = updated
            local.updatedAt = Date()
            localApps[app.bundleId] = local
            saveLocalApps()
        } else {
            localApps[app.bundleId] = LocalApp(bundleId: app.bundleId, ipaPath: "", injectedPath: nil, iconPath: nil, announcement: updated, update: nil, updatedAt: Date())
            saveLocalApps()
        }
        showToast(synced ? "已保存" : "同步失败，已保存本地", error: !synced)
        return synced
    }

    func loadRemoteAnnouncement(for app: AppItem) async -> AnnouncementConfig? {
        guard app.id > 0 else { return localApps[app.bundleId]?.announcement }
        if let remote = try? await APIClient.shared.fetchAnnouncement(appId: app.id) {
            if var local = localApps[app.bundleId] {
                local.announcement = remote
                localApps[app.bundleId] = local
            } else {
                localApps[app.bundleId] = LocalApp(bundleId: app.bundleId, ipaPath: "", injectedPath: nil, iconPath: nil, announcement: remote, update: nil, updatedAt: Date())
            }
            saveLocalApps()
            return remote
        }
        return localApps[app.bundleId]?.announcement
    }

    func updateConfig(for app: AppItem) -> UpdateConfig {
        if let local = localApps[app.bundleId]?.update {
            return local
        }
        var sample = UpdateConfig.sample(appId: app.id)
        sample.version = app.version
        return sample
    }

    @discardableResult
    func saveUpdate(_ config: UpdateConfig, for app: AppItem) async -> Bool {
        var updated = config
        updated.appId = app.id
        var synced = true
        do {
            let result = try await APIClient.shared.saveUpdate(updated)
            updated.id = result.id
        } catch {
            synced = false
        }
        if var local = localApps[app.bundleId] {
            local.update = updated
            local.updatedAt = Date()
            localApps[app.bundleId] = local
            saveLocalApps()
        } else {
            localApps[app.bundleId] = LocalApp(bundleId: app.bundleId, ipaPath: "", injectedPath: nil, iconPath: nil, announcement: nil, update: updated, updatedAt: Date())
            saveLocalApps()
        }
        showToast(synced ? "已保存" : "同步失败，已保存本地", error: !synced)
        return synced
    }

    func loadRemoteUpdate(for app: AppItem) async -> UpdateConfig? {
        guard app.id > 0 else { return localApps[app.bundleId]?.update }
        if let remote = try? await APIClient.shared.fetchUpdate(appId: app.id) {
            if var local = localApps[app.bundleId] {
                local.update = remote
                localApps[app.bundleId] = local
            } else {
                localApps[app.bundleId] = LocalApp(bundleId: app.bundleId, ipaPath: "", injectedPath: nil, iconPath: nil, announcement: nil, update: remote, updatedAt: Date())
            }
            saveLocalApps()
            return remote
        }
        return localApps[app.bundleId]?.update
    }

    // MARK: - 本地持久化

    private func loadLocalApps() {
        guard let data = try? Data(contentsOf: localAppsURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([LocalApp].self, from: data) {
            localApps = Dictionary(uniqueKeysWithValues: decoded.map { ($0.bundleId, $0) })
        }
    }

    private func saveLocalApps() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(Array(localApps.values)) {
            try? data.write(to: localAppsURL, options: .atomic)
        }
    }
}
