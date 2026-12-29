import SwiftUI

@MainActor
struct SidebarContent: View {
    @EnvironmentObject private var appState: AppState
    var onSelect: (Route) -> Void

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(Color.brand.opacity(0.15))
                            .frame(width: 52, height: 52)
                        Text(String(appState.user?.nickname.prefix(1) ?? "星").uppercased())
                            .font(.title3.weight(.semibold))
                            .foregroundColor(.brand)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(appState.user?.nickname ?? "未登录")
                            .font(.headline)
                        Text(appState.user?.email ?? "-")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                        Text(APIClient.shared.serverURL.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: ""))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 6)
            }

            Section("账户") {
                SidebarRow(icon: "person.crop.circle", title: "账户信息") {
                    onSelect(.account)
                }
            }

            Section("功能") {
                SidebarRow(icon: "square.grid.2x2", title: "软件管理") {
                    onSelect(.softwareManagement)
                }
                if let firstApp = appState.apps.first {
                    SidebarRow(icon: "wrench.and.screwdriver", title: "手动模式辅助") {
                        onSelect(.manualMode(firstApp.bundleId))
                    }
                } else {
                    SidebarRow(icon: "wrench.and.screwdriver", title: "手动模式辅助") {
                        appState.showToast("请先导入 IPA", error: true)
                    }
                }
                SidebarRow(icon: "flame", title: "云注入签名") {
                    onSelect(.signing)
                }
                SidebarRow(icon: "heart", title: "支持作者") {
                    onSelect(.support)
                }
            }

            Section("其他") {
                SidebarRow(icon: "doc.text", title: "更新日志") {
                    onSelect(.changelogs)
                }
                SidebarRow(icon: "book", title: "使用说明") {
                    onSelect(.help)
                }
                SidebarRow(icon: "exclamationmark.bubble", title: "问题反馈") {
                    onSelect(.feedback)
                }
                Button {
                    if let url = URL(string: AppInfo.githubURL) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("GitHub", systemImage: "link")
                        .foregroundColor(.primary)
                }
                SidebarRow(icon: "info.circle", title: "关于软件") {
                    onSelect(.about)
                }
            }

            Section {
                Text("© 2026 星云云络（IOCC）科技 版权所有 · 星云云控")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
    }
}

@MainActor
struct SidebarRow: View {
    let icon: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.body)
                    .foregroundColor(.brand)
                    .frame(width: 24)
                Text(title)
                    .foregroundColor(.primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary.opacity(0.5))
            }
        }
    }
}

enum AppInfo {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    static let githubURL = "https://github.com/xingyun-yunkong/xingyun-yunkong"
    static let copyright = "© 2026 星云云络（IOCC）科技 版权所有 · 星云云控"
}
