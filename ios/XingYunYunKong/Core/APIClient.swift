import Foundation
import UIKit

extension Notification.Name {
    static let unauthorized = Notification.Name("xy.unauthorized")
}

struct AnnouncementListPayload: Codable { let list: [AnnouncementConfig] }
struct UpdateListPayload: Codable { let list: [UpdateConfig] }
struct EmptyPayload: Codable {}
struct IDPayload: Codable { let id: Int }

/// 星云云控 API 客户端（async/await）
final class APIClient {
    static let shared = APIClient()

    private let session: URLSession
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    private init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 60
        configuration.waitsForConnectivity = false
        session = URLSession(configuration: configuration)
        decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
    }

    /// 服务器地址（默认 https://ios.iocc.uno）
    var serverURL: String {
        get {
            let value = UserDefaults.standard.string(forKey: "xy.serverURL") ?? "https://ios.iocc.uno"
            return value.isEmpty ? "https://ios.iocc.uno" : value
        }
        set {
            var value = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            while value.hasSuffix("/") { value.removeLast() }
            UserDefaults.standard.set(value, forKey: "xy.serverURL")
        }
    }

    var apiBaseURL: URL { URL(string: serverURL + "/api")! }
    var token: String? { Keychain.get("xy.userToken") }

    // MARK: - 基础请求

    private func buildRequest(method: String, path: String, query: [String: String], body: [String: Any]?, token: String?, authorized: Bool) throws -> URLRequest {
        let encodedPath = path.split(separator: "/").map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }.joined(separator: "/")
        guard var components = URLComponents(url: apiBaseURL.appendingPathComponent(encodedPath), resolvingAgainstBaseURL: false) else {
            throw APIError(message: "服务器地址无效", statusCode: 0)
        }
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else {
            throw APIError(message: "请求地址无效", statusCode: 0)
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let effectiveToken = token ?? (authorized ? self.token : nil)
        if let effectiveToken = effectiveToken {
            request.setValue("Bearer \(effectiveToken)", forHTTPHeaderField: "Authorization")
        }
        if let body = body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    private func perform<T: Decodable>(_ request: URLRequest, as type: T.Type) async throws -> T {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw APIError(message: "网络连接失败：\(error.localizedDescription)", statusCode: 0)
        }
        guard let http = response as? HTTPURLResponse else {
            throw APIError(message: "网络响应异常", statusCode: 0)
        }
        let decoded = try? decoder.decode(APIResponse<T>.self, from: data)
        if http.statusCode == 401, request.value(forHTTPHeaderField: "Authorization") != nil,
           request.url?.path.hasSuffix("/auth/logout") != true {
            await MainActor.run {
                NotificationCenter.default.post(name: .unauthorized, object: nil)
            }
        }
        if let decoded = decoded, decoded.code == 0 {
            if let value = decoded.data { return value }
            if let empty = EmptyPayload() as? T { return empty }
            throw APIError(message: decoded.message, statusCode: http.statusCode)
        }
        throw APIError(message: decoded?.message ?? "请求失败（\(http.statusCode)）", statusCode: http.statusCode)
    }

    func send<T: Decodable>(_ method: String, _ path: String, query: [String: String] = [:], body: [String: Any]? = nil, token: String? = nil, authorized: Bool = true, as type: T.Type = T.self) async throws -> T {
        let request = try buildRequest(method: method, path: path, query: query, body: body, token: token, authorized: authorized)
        return try await perform(request, as: type)
    }

    func dictionary<T: Encodable>(_ value: T) throws -> [String: Any] {
        let data = try encoder.encode(value)
        guard let dictionary = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw APIError(message: "参数编码失败", statusCode: 0)
        }
        return dictionary
    }

    // MARK: - 认证

    func sendCode(email: String, purpose: String) async throws -> EmptyPayload {
        try await send("POST", "auth/send-code", body: ["email": email, "purpose": purpose], authorized: false)
    }

    func register(email: String, code: String, password: String) async throws -> AuthPayload {
        try await send("POST", "auth/register", body: [
            "email": email, "code": code, "password": password, "device_name": UIDevice.current.name,
        ], authorized: false)
    }

    func login(email: String, password: String) async throws -> AuthPayload {
        try await send("POST", "auth/login", body: [
            "email": email, "password": password, "device_name": UIDevice.current.name,
        ], authorized: false)
    }

    func logout() async throws -> EmptyPayload {
        try await send("POST", "auth/logout")
    }

    func me() async throws -> MePayload {
        try await send("GET", "auth/me")
    }

    func resetPassword(email: String, code: String, password: String) async throws -> EmptyPayload {
        try await send("POST", "auth/reset-password", body: ["email": email, "code": code, "password": password], authorized: false)
    }

    // MARK: - 应用管理（App 端使用用户 Token 访问统计接口）

    func fetchStatsApps(search: String = "") async throws -> StatsAppsPayload {
        var query: [String: String] = [:]
        if !search.isEmpty { query["search"] = search }
        return try await send("GET", "admin/stats/apps", query: query)
    }

    func createApp(_ app: AppItem) async throws -> IDPayload {
        try await send("POST", "admin/apps", body: appBody(app))
    }

    func updateApp(id: Int, app: AppItem) async throws -> EmptyPayload {
        try await send("PUT", "admin/apps/\(id)", body: appBody(app))
    }

    func deleteApp(id: Int) async throws -> EmptyPayload {
        try await send("DELETE", "admin/apps/\(id)")
    }

    private func appBody(_ app: AppItem) -> [String: Any] {
        [
            "bundle_id": app.bundleId, "name": app.name, "version": app.version, "build": app.build,
            "channel": app.channel, "icon_url": app.iconUrl, "remark": app.remark,
            "announcement_enabled": app.announcementEnabled, "update_enabled": app.updateEnabled, "stats_enabled": app.statsEnabled,
        ]
    }

    // MARK: - 远程公告 / 应用升级

    func fetchAnnouncement(appId: Int) async throws -> AnnouncementConfig? {
        let payload: AnnouncementListPayload = try await send("GET", "admin/announcements", query: ["app_id": String(appId)])
        return payload.list.first
    }

    func saveAnnouncement(_ config: AnnouncementConfig) async throws -> IDPayload {
        let body = try dictionary(config)
        if let id = config.id {
            return try await send("PUT", "admin/announcements/\(id)", body: body)
        }
        return try await send("POST", "admin/announcements", body: body)
    }

    func fetchUpdate(appId: Int) async throws -> UpdateConfig? {
        let payload: UpdateListPayload = try await send("GET", "admin/updates", query: ["app_id": String(appId)])
        return payload.list.first
    }

    func saveUpdate(_ config: UpdateConfig) async throws -> IDPayload {
        let body = try dictionary(config)
        if let id = config.id {
            return try await send("PUT", "admin/updates/\(id)", body: body)
        }
        return try await send("POST", "admin/updates", body: body)
    }

    // MARK: - 内容

    func fetchChangelogs() async throws -> ChangelogListPayload {
        try await send("GET", "app/changelogs")
    }

    func fetchChangelog(id: Int) async throws -> ChangelogDetail {
        try await send("GET", "app/changelogs/\(id)")
    }

    func fetchHelpList() async throws -> HelpListPayload {
        try await send("GET", "app/help")
    }

    func fetchHelp(id: Int) async throws -> HelpDetail {
        try await send("GET", "app/help/\(id)")
    }

    func fetchFeedbackList() async throws -> FeedbackListPayload {
        try await send("GET", "app/feedback")
    }

    func fetchFeedback(id: Int) async throws -> FeedbackDetail {
        try await send("GET", "app/feedback/\(id)")
    }

    func createFeedback(type: String, content: String, contact: String, images: [Data]) async throws -> FeedbackCreatePayload {
        guard let url = URL(string: serverURL + "/api/app/feedback") else {
            throw APIError(message: "服务器地址无效", statusCode: 0)
        }
        let boundary = "----XYBoundary\(UUID().uuidString)"
        var body = Data()
        func appendField(_ name: String, _ value: String) {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
            body.append(value.data(using: .utf8)!)
            body.append("\r\n".data(using: .utf8)!)
        }
        appendField("type", type)
        appendField("content", content)
        appendField("contact", contact)
        for (index, image) in images.enumerated() {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"images[]\"; filename=\"image\(index).jpg\"\r\n".data(using: .utf8)!)
            body.append("Content-Type: image/jpeg\r\n\r\n".data(using: .utf8)!)
            body.append(image)
            body.append("\r\n".data(using: .utf8)!)
        }
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if let token = token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = body
        return try await perform(request, as: FeedbackCreatePayload.self)
    }

    // MARK: - 支持作者

    func fetchSupportConfig() async throws -> SupportConfig {
        try await send("GET", "app/support/config")
    }

    func createSupportOrder(amount: Double, payType: String, remark: String) async throws -> SupportOrderCreatePayload {
        try await send("POST", "app/support/order", body: ["amount": amount, "pay_type": payType, "remark": remark])
    }

    func fetchSupportOrders() async throws -> SupportOrdersPayload {
        try await send("GET", "app/support/orders")
    }

    func fetchSupportOrder(orderNo: String) async throws -> SupportOrder {
        try await send("GET", "app/support/order/\(orderNo)")
    }

    // MARK: - 服务器连通性

    func testServerConnection() async -> String? {
        guard let url = URL(string: serverURL + "/api/health") else { return "服务器地址无效" }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return "服务器返回异常状态"
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any], (json["code"] as? Int) == 0 else {
                return "响应格式不正确"
            }
            return nil
        } catch {
            return "无法连接服务器：\(error.localizedDescription)"
        }
    }
}
