import SwiftUI

@MainActor
struct AboutView: View {
    private let dependencies: [(name: String, license: String, note: String)] = [
        ("ZSign", "MIT License", "iOS 应用签名引擎（本地重签，不启用其 dylib 注入参数）"),
        ("ZIPFoundation", "MIT License", "IPA 解压、注入后重新打包与校验"),
        ("PHPMailer", "LGPL-2.1", "后台 SMTP 邮件发送（邮箱验证码）"),
        ("OpenSSL", "Apache License 2.0", "ZSign 的密码学依赖"),
        ("SwiftUI / UIKit / WebKit / Security", "Apple System Frameworks", "系统原生界面、网页渲染、Keychain 与证书校验"),
    ]

    var body: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(Color.brand)
                            .frame(width: 84, height: 84)
                            .shadow(color: Color.brand.opacity(0.3), radius: 12, x: 0, y: 6)
                        Image(systemName: "flame.fill")
                            .font(.system(size: 38, weight: .semibold))
                            .foregroundColor(.white)
                    }
                    Text("星云云控")
                        .font(.title2.weight(.bold))
                    Text("版本 \(AppInfo.version)（Build \(AppInfo.build)）")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    Text("iOS 云注入 · 远程公告 · 应用升级 · 自动签名管理工具")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .listRowBackground(Color.clear)
            }

            Section("更新说明") {
                Text("星云云控用于管理自用 iOS 应用的云注入与自动签名：导入 IPA 后可为应用配置远程公告、应用升级与应用统计，注入强加载 CloudInject.dylib 并导出未签名 IPA，再使用自备证书完成本地重签或调用远程签名 API。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("免责声明") {
                Text("本软件仅用于学习、研究与自用应用管理。使用者应确保对所导入、注入、签名和分发的应用与证书拥有合法权利，并遵守所在地区法律法规及 Apple 相关协议。因使用本软件产生的任何版权、签名、分发或法律纠纷，均由使用者自行承担，开发者不承担任何责任。请勿将本软件用于侵犯他人知识产权、传播恶意软件或其他违法用途。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("开源依赖许可清单") {
                ForEach(Array(dependencies.enumerated()), id: \.offset) { _, item in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(item.name)
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            StatusBadge(text: item.license, color: .brand)
                        }
                        Text(item.note)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 2)
                }
            }

            Section {
                Button {
                    if let url = URL(string: AppInfo.githubURL) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    HStack {
                        Label("GitHub 项目仓库", systemImage: "link")
                            .foregroundColor(.primary)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .buttonStyle(.plain)
                LabeledContent("服务器", value: APIClient.shared.serverURL)
                LabeledContent("API", value: APIClient.shared.serverURL + "/api")
            } header: {
                Text("相关链接")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(AppInfo.copyright)
                    Text("本软件为自用管理工具，未在 App Store 上架；未签名 IPA 需自行使用合规证书签名后安装。")
                }
                .font(.caption2)
                .foregroundColor(.secondary)
                .padding(.top, 4)
            }
        }
        .navigationTitle("关于软件")
        .navigationBarTitleDisplayMode(.inline)
    }
}
