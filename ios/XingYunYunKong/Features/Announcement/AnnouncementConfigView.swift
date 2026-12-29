import SwiftUI

@MainActor
struct AnnouncementConfigView: View {
    @EnvironmentObject private var appState: AppState
    let bundleId: String

    @State private var config = AnnouncementConfig.sample(appId: 0)
    @State private var loaded = false
    @State private var saving = false
    @State private var showResetConfirm = false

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
        .navigationTitle("远程公告")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("保存") { save() }
                    .font(.body.weight(.semibold))
                    .disabled(saving || !loaded)
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button(role: .destructive) {
                        showResetConfirm = true
                    } label: {
                        Label("恢复默认示例", systemImage: "arrow.counterclockwise")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .task { await load() }
        .confirmationDialog("恢复默认示例文案？", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("恢复默认", role: .destructive) {
                if let app = appState.app(for: bundleId) {
                    config = AnnouncementConfig.sample(appId: app.id)
                }
            }
            Button("取消", role: .cancel) {}
        }
    }

    // MARK: - 内容

    @ViewBuilder
    private var content: some View {
        Section("基础内容") {
            TextField("标题", text: $config.title)
            TextField(hintPlaceholder, text: $config.content, axis: .vertical)
                .lineLimit(3...8)
        }

        Section {
            Toggle("智能提醒", isOn: $config.smartReminder)
        } header: {
            Text("智能提醒")
        } footer: {
            Text("当显示内容发生变化时才展示，内容相同则不展示。")
        }

        Section("显示模式") {
            ForEach(AnnouncementConfig.modes) { item in
                Button {
                    config.mode = item.id
                } label: {
                    HStack {
                        Text(item.name)
                            .foregroundColor(.primary)
                        Spacer()
                        if config.mode == item.id {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundColor(.brand)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }

        Section("点击空白处取消") {
            Picker("点击空白处", selection: $config.cancelable) {
                Text("可以取消").tag(true)
                Text("不可取消").tag(false)
            }
            .pickerStyle(.segmented)
        }

        Section("对话框主题颜色") {
            HStack(spacing: 12) {
                Circle()
                    .fill(Color(hex: config.themeColor))
                    .frame(width: 26, height: 26)
                    .overlay(Circle().stroke(Color.primary.opacity(0.15), lineWidth: 1))
                TextField("#008577", text: $config.themeColor)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                ForEach(["#008577", "#D81B60", "#1976D2", "#F57C00"], id: \.self) { hex in
                    Button {
                        config.themeColor = hex
                    } label: {
                        Circle()
                            .fill(Color(hex: hex))
                            .frame(width: 22, height: 22)
                            .overlay(
                                Circle().stroke(
                                    Color.primary.opacity(config.themeColor.lowercased() == hex.lowercased() ? 0.65 : 0.1),
                                    lineWidth: 2
                                )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        buttonSection(
            title: "确定按钮配置",
            text: $config.confirmText,
            placeholder: "确定（留空则不显示）",
            action: $config.confirmAction,
            url: $config.confirmUrl
        )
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

        Section {
            Toggle("启用公告", isOn: $config.enabled)
        } footer: {
            Text("关闭后注入客户端不会展示公告；应用配置页的「远程公告」开关也需开启。")
        }
    }

    private var hintPlaceholder: String {
        switch config.mode {
        case "browser":
            return "请在此处填写链接"
        case "html":
            return "请在此处填写纯 HTML 代码"
        default:
            return "内容"
        }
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
            Text("按钮文字留空则不显示该按钮；动作为「跳转浏览器」时需填写有效的 http(s) 链接。")
        }
    }

    // MARK: - 数据

    @MainActor
    private func load() async {
        guard let app = appState.app(for: bundleId) else {
            loaded = true
            return
        }
        config = appState.announcement(for: app)
        loaded = true
        if let remote = await appState.loadRemoteAnnouncement(for: app) {
            config = remote
        }
    }

    private func save() {
        guard !saving else { return }
        let title = config.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            appState.showToast("请填写公告标题", error: true)
            return
        }
        if config.mode == "html" && config.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            appState.showToast("请填写纯 HTML 代码", error: true)
            return
        }
        if config.mode == "browser" && !xyIsValidURL(config.content) {
            appState.showToast("请填写正确的链接", error: true)
            return
        }
        let checks: [(String, String, String)] = [
            ("确定", config.confirmAction, config.confirmUrl),
            ("取消", config.cancelAction, config.cancelUrl),
            ("额外", config.extraAction, config.extraUrl),
        ]
        for (label, action, url) in checks where action == "open_url" {
            guard xyIsValidURL(url) else {
                appState.showToast("\(label)按钮的跳转 URL 无效", error: true)
                return
            }
        }
        let theme = config.themeColor.trimmingCharacters(in: .whitespacesAndNewlines)
        if !theme.isEmpty, !theme.hasPrefix("#") {
            config.themeColor = "#" + theme
        }
        config.title = title
        guard let app = appState.app(for: bundleId) else { return }
        saving = true
        Task { @MainActor in
            _ = await appState.saveAnnouncement(config, for: app)
            saving = false
        }
    }
}
