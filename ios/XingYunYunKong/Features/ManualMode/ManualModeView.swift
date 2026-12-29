import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct ManualModeView: View {
    @EnvironmentObject private var appState: AppState
    let bundleId: String
    @Binding var path: [Route]

    @State private var showExporter = false
    @State private var document: JSONDocument?
    @State private var injecting = false

    private var app: AppItem? {
        appState.app(for: bundleId)
    }

    private var ipaInfo: IPAInfo? {
        guard let local = appState.localApps[bundleId], !local.ipaPath.isEmpty else { return nil }
        return IPAInspector.cachedInfo(for: local.ipaPath)
    }

    private var appDirectoryName: String {
        ipaInfo?.appDirectoryName ?? "xxx.app"
    }

    private var executableName: String {
        ipaInfo?.executableName ?? "xxx"
    }

    private var apiBaseURL: String {
        APIClient.shared.serverURL + "/api"
    }

    private var configPath: String {
        "Payload/\(appDirectoryName)/config.json"
    }

    private var dylibPath: String {
        "Payload/\(appDirectoryName)/Frameworks/CloudInject.dylib"
    }

    private var loadCommand: String {
        "insert_dylib --strip-codesig --inplace '@executable_path/Frameworks/CloudInject.dylib' 'Payload/\(appDirectoryName)/\(executableName)'"
    }

    var body: some View {
        Group {
            if let app = app {
                content(app)
            } else {
                MissingAppView()
            }
        }
        .navigationTitle("手动模式辅助")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(
            isPresented: $showExporter,
            document: document,
            contentType: .json,
            defaultFilename: "config.json"
        ) { result in
            switch result {
            case .success(let url):
                appState.showToast("已导出 \(url.lastPathComponent)")
            case .failure(let error):
                appState.showToast("导出失败：\(error.localizedDescription)", error: true)
            }
        }
    }

    @ViewBuilder
    private func content(_ app: AppItem) -> some View {
        Form {
            Section("当前应用") {
                LabeledContent("应用名称", value: app.name.isEmpty ? app.bundleId : app.name)
                LabeledContent("Bundle ID", value: app.bundleId)
                LabeledContent("版本", value: app.version.isEmpty ? "-" : app.version)
                LabeledContent("Build", value: app.build.isEmpty ? "-" : app.build)
                LabeledContent("渠道", value: app.channel.isEmpty ? "default" : app.channel)
                LabeledContent("API 地址", value: apiBaseURL)
            }

            Section {
                Button {
                    exportConfig(app)
                } label: {
                    Label("生成并导出 config.json", systemImage: "square.and.arrow.up")
                        .foregroundColor(.brand)
                }
                .buttonStyle(.plain)
                CopyRow(title: "Bundle ID", value: app.bundleId)
                CopyRow(title: "配置路径", value: configPath)
                CopyRow(title: "Dylib 路径", value: dylibPath)
                CopyRow(title: "加载命令", value: loadCommand)
            } header: {
                Text("配置与复制")
            } footer: {
                Text("config.json 放在 Payload/xxx.app/ 根目录；CloudInject.dylib 放在 Payload/xxx.app/Frameworks/；加载命令写入主程序的 LC_LOAD_DYLIB。")
            }

            Section("手动步骤") {
                stepRow(1, "导入 IPA", "在主页右下角「+」导入 IPA，应用会自动解析 Bundle ID、版本与 Build。")
                stepRow(2, "配置公告 / 升级 / 统计", "在应用配置页开启远程公告或应用升级，并完成详细配置后保存。")
                stepRow(3, "注入 dylib", "解压 IPA，将 CloudInject.dylib 复制到 .app/Frameworks/，用 insert_dylib 写入强加载 LC_LOAD_DYLIB，并写入 config.json。")
                stepRow(4, "导出未签名 IPA", "删除 .app/_CodeSignature 与 embedded.mobileprovision，以 Payload/ 为根目录重新打包为 .ipa。")
                stepRow(5, "进入云注入签名完成签名", "在「云注入签名」导入自备证书，选择刚导出的 IPA 完成重签。")
            }

            Section {
                Button {
                    path.append(.signing)
                } label: {
                    Label("前往云注入签名", systemImage: "flame.fill")
                        .foregroundColor(.brand)
                }
                .buttonStyle(.plain)
                Button {
                    Task { @MainActor in await retryAutoInject(app) }
                } label: {
                    HStack {
                        Label(injecting ? "正在自动注入…" : "尝试自动注入", systemImage: "wand.and.stars")
                            .foregroundColor(.brand)
                        Spacer()
                        if injecting { ProgressView() }
                    }
                }
                .buttonStyle(.plain)
                .disabled(injecting)
            }

            Section {
                checkRow("Bundle ID 与云端应用记录一致")
                checkRow("config.json 位于 Payload/xxx.app/ 根目录，且 apiBaseUrl 指向 \(apiBaseURL)")
                checkRow("CloudInject.dylib 位于 Payload/xxx.app/Frameworks/，架构为 arm64")
                checkRow("主程序 Mach-O 已写入 LC_LOAD_DYLIB：@executable_path/Frameworks/CloudInject.dylib")
                checkRow("已删除旧的 _CodeSignature 目录与 embedded.mobileprovision")
                checkRow("IPA 以 Payload/ 为根目录，且主程序为 arm64、未加密（cryptid = 0）")
                checkRow("服务器可访问，应用已开启远程公告 / 应用升级且配置已发布")
            } header: {
                Text("自动注入失败时的检查清单")
            } footer: {
                Text("注入为强加载：只删除 Frameworks/CloudInject.dylib 而保留 load command 会导致 App 启动报 Library not loaded 崩溃；删除 load command 则 App 正常启动但不展示公告。")
            }
        }
        .listStyle(.insetGrouped)
    }

    private func stepRow(_ index: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(index)")
                .font(.caption.weight(.bold))
                .foregroundColor(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.brand))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
    }

    private func checkRow(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "checkmark.circle")
                .font(.footnote)
                .foregroundColor(.brand)
                .padding(.top, 1)
            Text(text)
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func exportConfig(_ app: AppItem) {
        let payload: [String: Any] = [
            "apiBaseUrl": apiBaseURL,
            "channel": app.channel.isEmpty ? "default" : app.channel,
            "requestTimeout": 4,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) else {
            appState.showToast("生成配置失败", error: true)
            return
        }
        document = JSONDocument(data: data)
        showExporter = true
    }

    @MainActor
    private func retryAutoInject(_ app: AppItem) async {
        guard !injecting else { return }
        injecting = true
        defer { injecting = false }
        do {
            let url = try await appState.inject(app: app)
            appState.showToast("已导出 \(url.lastPathComponent)")
        } catch {
            appState.showToast("注入失败：\(error.localizedDescription)", error: true)
        }
    }
}
