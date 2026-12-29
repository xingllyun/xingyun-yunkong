import Foundation

// MARK: - 通用响应

struct APIResponse<T: Decodable>: Decodable {
    let code: Int
    let message: String
    let data: T?
}

struct EmptyData: Codable {}

struct APIError: LocalizedError {
    let message: String
    let statusCode: Int

    var errorDescription: String? { message }
}

// MARK: - 用户

struct User: Codable, Identifiable, Equatable {
    let id: Int
    let email: String
    let nickname: String
    let status: String
    let createdAt: String?
    let lastLoginAt: String?
}

struct AuthPayload: Codable {
    let token: String
    let expiresAt: String
    let user: User
}

struct MePayload: Codable {
    let user: User
}

// MARK: - 应用

struct AppItem: Codable, Identifiable, Equatable {
    var id: Int
    var bundleId: String
    var name: String
    var version: String
    var build: String
    var channel: String
    var iconUrl: String
    var remark: String
    var announcementEnabled: Bool
    var updateEnabled: Bool
    var statsEnabled: Bool
    var todayUsers: Int?
    var createdAt: String?
    var updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, name, version, build, channel, remark
        case bundleId, iconUrl, announcementEnabled, updateEnabled, statsEnabled, todayUsers, createdAt, updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(Int.self, forKey: .id)) ?? 0
        bundleId = (try? c.decode(String.self, forKey: .bundleId)) ?? ""
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        version = (try? c.decode(String.self, forKey: .version)) ?? ""
        build = (try? c.decode(String.self, forKey: .build)) ?? ""
        channel = (try? c.decode(String.self, forKey: .channel)) ?? "default"
        iconUrl = (try? c.decode(String.self, forKey: .iconUrl)) ?? ""
        remark = (try? c.decode(String.self, forKey: .remark)) ?? ""
        announcementEnabled = (try? c.decode(Bool.self, forKey: .announcementEnabled)) ?? false
        updateEnabled = (try? c.decode(Bool.self, forKey: .updateEnabled)) ?? false
        statsEnabled = (try? c.decode(Bool.self, forKey: .statsEnabled)) ?? true
        todayUsers = try? c.decode(Int.self, forKey: .todayUsers)
        createdAt = try? c.decode(String.self, forKey: .createdAt)
        updatedAt = try? c.decode(String.self, forKey: .updatedAt)
    }

    init(id: Int, bundleId: String, name: String, version: String, build: String, channel: String,
         iconUrl: String = "", remark: String = "", announcementEnabled: Bool = false,
         updateEnabled: Bool = false, statsEnabled: Bool = true, todayUsers: Int? = nil) {
        self.id = id
        self.bundleId = bundleId
        self.name = name
        self.version = version
        self.build = build
        self.channel = channel
        self.iconUrl = iconUrl
        self.remark = remark
        self.announcementEnabled = announcementEnabled
        self.updateEnabled = updateEnabled
        self.statsEnabled = statsEnabled
        self.todayUsers = todayUsers
    }
}

struct StatsAppsPayload: Codable {
    let list: [AppItem]
    let date: String?
}

// MARK: - 公告 / 升级配置

struct AnnouncementOption: Identifiable, Hashable {
    let id: String
    let name: String
}

struct AnnouncementConfig: Codable, Equatable {
    var id: Int?
    var appId: Int
    var title: String
    var content: String
    var mode: String
    var smartReminder: Bool
    var cancelable: Bool
    var themeColor: String
    var confirmText: String
    var confirmAction: String
    var confirmUrl: String
    var cancelText: String
    var cancelAction: String
    var cancelUrl: String
    var extraText: String
    var extraAction: String
    var extraUrl: String
    var enabled: Bool

    static let modes: [AnnouncementOption] = [
        AnnouncementOption(id: "toast", name: "Toast 提示"),
        AnnouncementOption(id: "system", name: "系统对话框"),
        AnnouncementOption(id: "beautified", name: "美化版对话框"),
        AnnouncementOption(id: "ios", name: "IOS 风格对话框"),
        AnnouncementOption(id: "browser", name: "浏览器对话框"),
        AnnouncementOption(id: "html", name: "HTML 对话框"),
    ]

    static let actions: [AnnouncementOption] = [
        AnnouncementOption(id: "none", name: "无操作"),
        AnnouncementOption(id: "close", name: "关闭"),
        AnnouncementOption(id: "open_url", name: "跳转浏览器"),
        AnnouncementOption(id: "copy", name: "复制"),
    ]

    static func sample(appId: Int) -> AnnouncementConfig {
        AnnouncementConfig(
            id: nil, appId: appId,
            title: "星云聚合应用市场-公告",
            content: "欢迎你使用",
            mode: "ios", smartReminder: true, cancelable: true, themeColor: "#008577",
            confirmText: "确定", confirmAction: "close", confirmUrl: "",
            cancelText: "星云聚合应用市场", cancelAction: "open_url", cancelUrl: "https://www.vccx.asia",
            extraText: "星云 AI", extraAction: "open_url", extraUrl: "https://ai.vccx.asia",
            enabled: true
        )
    }
}

struct UpdateConfig: Codable, Equatable {
    var id: Int?
    var appId: Int
    var title: String
    var content: String
    var version: String
    var build: String
    var downloadUrl: String
    var forceUpdate: Bool
    var cancelable: Bool
    var confirmText: String
    var confirmAction: String
    var confirmUrl: String
    var cancelText: String
    var cancelAction: String
    var cancelUrl: String
    var extraText: String
    var extraAction: String
    var extraUrl: String
    var enabled: Bool

    static func sample(appId: Int) -> UpdateConfig {
        UpdateConfig(
            id: nil, appId: appId, title: "发现新版本", content: "", version: "", build: "",
            downloadUrl: "", forceUpdate: false, cancelable: true,
            confirmText: "立即更新", confirmAction: "open_url", confirmUrl: "",
            cancelText: "", cancelAction: "none", cancelUrl: "",
            extraText: "", extraAction: "none", extraUrl: "",
            enabled: true
        )
    }
}

// MARK: - 内容

struct ChangelogItem: Codable, Identifiable, Equatable {
    let id: Int
    let version: String
    let title: String
    let summary: String
    let coverUrl: String
    let releasedAt: String
    let pinned: Bool
}

struct ChangelogListPayload: Codable {
    let list: [ChangelogItem]
}

struct ChangelogDetail: Codable, Identifiable {
    let id: Int
    let version: String
    let title: String
    let summary: String
    let coverUrl: String
    let releasedAt: String
    let pinned: Bool
    let content: String
    let contentFormat: String
    let contentHtml: String
}

struct HelpItem: Codable, Identifiable, Equatable {
    let id: Int
    let title: String
    let category: String
    let sortOrder: Int
}

struct HelpListPayload: Codable {
    let list: [HelpItem]
}

struct HelpDetail: Codable, Identifiable {
    let id: Int
    let title: String
    let category: String
    let content: String
    let contentFormat: String
    let contentHtml: String
}

struct FeedbackItem: Codable, Identifiable, Equatable {
    let id: Int
    let ticketNo: String
    let type: String
    let content: String
    let status: String
    let replyCount: Int
    let hasNewReply: Bool
    let createdAt: String
    let updatedAt: String

    var typeName: String {
        switch type {
        case "bug": return "Bug"
        case "feature": return "功能建议"
        default: return "其他"
        }
    }

    var statusName: String {
        switch status {
        case "pending": return "待处理"
        case "processing": return "处理中"
        case "replied": return "已回复"
        case "closed": return "已关闭"
        default: return status
        }
    }
}

struct FeedbackListPayload: Codable {
    let list: [FeedbackItem]
}

struct FeedbackReply: Codable, Identifiable {
    let id: Int
    let content: String
    let createdAt: String
}

struct FeedbackImage: Codable {
    let url: String
    let mime: String
}

struct FeedbackDetail: Codable {
    let id: Int
    let ticketNo: String
    let type: String
    let content: String
    let contact: String
    let status: String
    let hasNewReply: Bool
    let createdAt: String
    let updatedAt: String
    let images: [FeedbackImage]
    let replies: [FeedbackReply]
}

struct FeedbackCreatePayload: Codable {
    let id: Int
    let ticketNo: String
    let status: String
}

// MARK: - 支持作者

struct SupportChannel: Codable, Identifiable, Equatable {
    let type: String
    let name: String
    var id: String { type }
}

struct SupportConfig: Codable {
    let enabled: Bool
    let minAmount: Double
    let amounts: [Int]
    let channels: [SupportChannel]
    let remarkMax: Int
}

struct SupportOrder: Codable, Identifiable, Equatable {
    let orderNo: String
    let amount: String
    let payType: String
    let payTypeName: String
    let remark: String
    let status: String
    let createdAt: String
    let paidAt: String?
    var id: String { orderNo }

    var statusName: String {
        switch status {
        case "pending": return "待支付"
        case "paid": return "已支付"
        case "closed": return "已关闭"
        case "refunded": return "已退款"
        default: return status
        }
    }
}

struct SupportOrderCreatePayload: Codable {
    let orderNo: String
    let amount: String
    let payType: String
    let status: String
    let payUrl: String
}

struct SupportOrdersPayload: Codable {
    let list: [SupportOrder]
}

// MARK: - 本地数据

struct LocalApp: Codable, Equatable {
    var bundleId: String
    var ipaPath: String
    var injectedPath: String?
    var iconPath: String?
    var announcement: AnnouncementConfig?
    var update: UpdateConfig?
    var updatedAt: Date
}

struct CertificateRecord: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var teamId: String
    var expiry: Date
    var profileName: String
    var profileTeamId: String
    var appIdPattern: String
    var profileExpiry: Date
    var deviceCount: Int
    var getTaskAllow: Bool
    var p12FileName: String
    var profileFileName: String
    var isDefault: Bool
    var createdAt: Date
}

struct SignRecord: Codable, Identifiable, Equatable {
    var id: String
    var ipaName: String
    var outputPath: String
    var certificateName: String
    var date: Date
    var success: Bool
    var message: String
}

struct RemoteSignConfig: Codable, Equatable {
    var baseUrl: String
    var apiKey: String
    var timeout: Double
    var enabled: Bool

    static let empty = RemoteSignConfig(baseUrl: "", apiKey: "", timeout: 120, enabled: false)
}
