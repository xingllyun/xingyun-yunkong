import SwiftUI

@MainActor
struct UpgradeConfigView: View {
    @EnvironmentObject private var appState: AppState
    let bundleId: String

    @State private var config = UpdateConfig.sample(appId: 0)
    @State private var loaded = false
    @State private var saving = false

    var body: some View {
        Form {
            if !loaded {
                Section {
                    HStack {
                        Spacer()
                        ProgressView("加载中…")
                        Spacer()
                    }
                }
            } else {
                content
            }
        }
        .navigationTitle("应用升级")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("保存") { save() }
                    .font(.body.weight(.semibold))
                    .disabled(saving || !loaded)
            }
        }
        .task { await load() }
    }

    @ViewBuilder
    private var content: some View {
        Section {
            TextField("标题", text: $config.title)
            TextField("更新内容", text: $config.content, axis: .vertical)
                .lineLimit(3...8)
            TextField("下载链接", text: $config.downloadUrl)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        } header: {
            Text("基础内容")
        } footer: {
            Text("当前应用版本：v\(appState.app(for: bundleId)?.version ?? "-")（Build \(appState.app(for: bundleId)?.build ?? "-")）。客户端版本号或 Build 低于此处填写的值时才会提示升级。")
        }

        Section("版本信息") {
            TextField("新版本号，如 1.2.0", text: $config.version)
            TextField("新 Build，如 120", text: $config.build)
        }

        Section {
            Toggle("强制更新", isOn: $config.forceUpdate)
            Toggle("启用应用升级", isOn: $config.enabled)
        } footer: {
            Text("强制更新时客户端不显示取消按钮，点击空白处也无法关闭；请谨慎开启。")
        }

        Section("点击空白处取消") {
            Picker("点击空白处", selection: $config.cancelable) {
                Text("可以取消").tag(true)
                Text("不可取消").tag(false)
            }
            .pickerStyle(.segmented)
        }

        Section {
            TextField("立即更新", text: $config.confirmText)
            Picker("动作", selection: $config.confirmAction) {
                ForEach(AnnouncementConfig.actions) { item in
                    Text(item.name).tag(item.id)
                }
            }
            if config.confirmAction == "open_url" {
                TextField("跳转 URL（留空则使用下载链接）", text: $config.confirmUrl)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        } header: {
            Text("确认按钮配置")
        } footer: {
            Text("默认确认按钮为「立即更新」，动作「跳转浏览器」且 URL 留空时使用下载链接。")
        }

        buttonSection(
            title: "取消按钮配置",
            text: $config.cancelText,
            placeholder: "取消（留空则不显示）",
            action: $config.cancelAction,
            url: $config.cancelUrl
        )
        buttonSection(
            title: "额外按钮配置",
            text: $config.extraText,
            placeholder: "按钮文字（留空则不显示）",
            action: $config.extraAction,
            url: $config.extraUrl
        )
    }

    @ViewBuilder
    private func buttonSection(title: String, text: Binding<String>, placeholder: String, action: Binding<String>, url: Binding<String>) -> some View {
        Section {
            TextField(placeholder, text: text)
            Picker("动作", selection: action) {
                ForEach(AnnouncementConfig.actions) { item in
                    Text(item.name).tag(item.id)
                }
            }
            if action.wrappedValue == "open_url" {
                TextField("跳转 URL", text: url)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        } header: {
            Text(title)
        } footer: {
            Text("按钮文字留空则不显示该按钮。")
        }
    }

    // MARK: - 数据

    @MainActor
    private func load() async {
        guard let app = appState.app(for: bundleId) else {
            loaded = true
            return
        }
        config = appState.updateConfig(for: app)
        loaded = true
        if let remote = await appState.loadRemoteUpdate(for: app) {
            config = remote
        }
    }

    private func save() {
        guard !saving else { return }
        let title = config.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            appState.showToast("请填写升级标题", error: true)
            return
        }
        let download = config.downloadUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard xyIsValidURL(download) else {
            appState.showToast("请填写正确的下载链接", error: true)
            return
        }
        let newVersion = config.version.trimmingCharacters(in: .whitespacesAndNewlines)
        let newBuild = config.build.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newVersion.isEmpty || !newBuild.isEmpty else {
            appState.showToast("请至少填写新版本号或新 Build", error: true)
            return
        }
        if config.confirmAction == "open_url" {
            let confirm = config.confirmUrl.trimmingCharacters(in: .whitespacesAndNewlines)
            if confirm.isEmpty {
                config.confirmUrl = download
            } else if !xyIsValidURL(confirm) {
                appState.showToast("确认按钮的跳转 URL 无效", error: true)
                return
            }
        }
        let checks: [(String, String, String)] = [
            ("取消", config.cancelAction, config.cancelUrl),
            ("额外", config.extraAction, config.extraUrl),
        ]
        for (label, action, url) in checks where action == "open_url" {
            guard xyIsValidURL(url) else {
                appState.showToast("\(label)按钮的跳转 URL 无效", error: true)
                return
            }
        }
        config.title = title
        config.downloadUrl = download
        config.version = newVersion
        config.build = newBuild
        guard let app = appState.app(for: bundleId) else { return }
        saving = true
        Task { @MainActor in
            _ = await appState.saveUpdate(config, for: app)
            saving = false
        }
    }
}
