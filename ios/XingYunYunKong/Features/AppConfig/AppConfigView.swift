import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct AppConfigView: View {
    @EnvironmentObject private var appState: AppState
    let bundleId: String
    @Binding var path: [Route]

    @State private var showSettings = false
    @State private var showImporter = false
    @State private var showInjectConfirm = false
    @State private var showInjectDone = false
    @State private var lastInjectedURL: URL?

    private var app: AppItem? {
        appState.app(for: bundleId)
    }

    var body: some View {
        Group {
            if let app = app {
                content(app)
            } else {
                MissingAppView()
            }
        }
        .navigationTitle("\(app?.name ?? "") - 应用配置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showImporter = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("导入 IPA")
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("应用设置")
            }
        }
        .sheet(isPresented: $showSettings) {
            if let app = app {
                AppSettingsSheet(app: app)
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [HomeView.ipaType]) { result in
            switch result {
            case .failure(let error):
                appState.showToast("选择文件失败：\(error.localizedDescription)", error: true)
            case .success(let url):
                Task { @MainActor in
                    do {
                        let imported = try await appState.importIPA(from: url)
                        appState.showToast("已导入 \(imported.name)")
                    } catch {
                        appState.showToast("导入失败：\(error.localizedDescription)", error: true)
                    }
                }
            }
        }
        .confirmationDialog("注入并导出未签名 IPA？", isPresented: $showInjectConfirm, titleVisibility: .visible) {
            Button("开始注入") {
                Task { @MainActor in await performInject() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将写入强加载 CloudInject.dylib 与 config.json，移除旧签名，输出到 Documents/Exports。")
        }
        .alert("注入完成", isPresented: $showInjectDone) {
            Button("去签名") { path.append(.signing) }
            Button("完成", role: .cancel) {}
        } message: {
            Text("已导出 \(lastInjectedURL?.lastPathComponent ?? "")，可前往云注入签名完成签名。")
        }
    }

    // MARK: - 内容

    @ViewBuilder
    private func content(_ app: AppItem) -> some View {
        List {
            Section {
                header(app)
            }

            Section("功能") {
                // 远程公告
                HStack(spacing: 10) {
                    Button {
                        path.append(.announcement(app.bundleId))
                    } label: {
                        HStack(spacing: 12) {
                            iconBox("bell.badge")
                            VStack(alignment: .leading, spacing: 3) {
                                Text("远程公告")
                                    .foregroundColor(.primary)
                                Text("为 APP 加入远程公告，提示内容。")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 4)
                    Toggle("", isOn: announcementBinding(app))
                        .labelsHidden()
                        .tint(.accentPink)
                    Button {
                        path.append(.announcement(app.bundleId))
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.body)
                            .foregroundColor(.secondary)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("远程公告配置")
                }
                .padding(.vertical, 4)

                // 应用升级
                HStack(spacing: 10) {
                    Button {
                        path.append(.upgrade(app.bundleId))
                    } label: {
                        HStack(spacing: 12) {
                            iconBox("arrow.up.circle")
                            VStack(alignment: .leading, spacing: 3) {
                                Text("应用升级")
                                    .foregroundColor(.primary)
                                Text("加入升级系统，管理线上 APP。")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 4)
                    Toggle("", isOn: updateBinding(app))
                        .labelsHidden()
                        .tint(.accentPink)
                    Button {
                        path.append(.upgrade(app.bundleId))
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.body)
                            .foregroundColor(.secondary)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("应用升级配置")
                }
                .padding(.vertical, 4)

                // 应用统计
                HStack(spacing: 10) {
                    Button {
                        path.append(.stats)
                    } label: {
                        HStack(spacing: 12) {
                            iconBox("chart.bar")
                            VStack(alignment: .leading, spacing: 3) {
                                Text("应用统计")
                                    .foregroundColor(.primary)
                                Text("详细的使用情况。")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 4)
                    Button {
                        path.append(.stats)
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.body)
                            .foregroundColor(.secondary)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("应用统计")
                }
                .padding(.vertical, 4)
            }

            Section {
                Button {
                    showInjectConfirm = true
                } label: {
                    HStack(spacing: 12) {
                        iconBox("syringe")
                        VStack(alignment: .leading, spacing: 3) {
                            Text("注入并导出未签名 IPA")
                                .foregroundColor(.primary)
                            Text("写入 CloudInject.dylib 与 config.json，输出到 Documents/Exports")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 8)
                        if appState.injectingBundleId == app.bundleId {
                            ProgressView()
                        } else {
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.secondary.opacity(0.5))
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(appState.injectingBundleId != nil || !hasLocalIPA(app))

                if let local = appState.localApps[app.bundleId], let injected = local.injectedPath {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("最近注入")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text(URL(fileURLWithPath: injected).lastPathComponent)
                            .font(.footnote)
                            .foregroundColor(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            } header: {
                Text("云注入")
            } footer: {
                if !hasLocalIPA(app) {
                    Text("未找到本地 IPA，请先通过主页右下角「+」导入 IPA 文件。")
                } else {
                    Text("注入后可前往「云注入签名」使用自备证书签名，或通过「手动模式辅助」查看手动注入步骤。")
                }
            }

            Section {
                Button {
                    path.append(.manualMode(app.bundleId))
                } label: {
                    HStack {
                        Label("手动模式辅助", systemImage: "wrench.and.screwdriver")
                            .foregroundColor(.primary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.secondary.opacity(0.5))
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .listStyle(.insetGrouped)
    }

    private func header(_ app: AppItem) -> some View {
        HStack(spacing: 14) {
            AppIconView(bundleId: app.bundleId, iconUrl: app.iconUrl, size: 62)
            VStack(alignment: .leading, spacing: 4) {
                Text(app.name.isEmpty ? app.bundleId : app.name)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                Text(app.bundleId)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 6) {
                    if !app.version.isEmpty {
                        StatusBadge(text: "v\(app.version)", color: .brand)
                    }
                    if !app.build.isEmpty {
                        StatusBadge(text: "Build \(app.build)", color: .secondary)
                    }
                    StatusBadge(text: "渠道 \(app.channel.isEmpty ? "default" : app.channel)", color: .accentPink)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func iconBox(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(.brand)
            .frame(width: 34, height: 34)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.brand.opacity(0.12))
            )
    }

    // MARK: - 绑定

    private func announcementBinding(_ app: AppItem) -> Binding<Bool> {
        Binding(
            get: { appState.app(for: app.bundleId)?.announcementEnabled ?? false },
            set: { value in
                guard var updated = appState.app(for: app.bundleId) else { return }
                updated.announcementEnabled = value
                Task { @MainActor in await appState.updateApp(updated) }
            }
        )
    }

    private func updateBinding(_ app: AppItem) -> Binding<Bool> {
        Binding(
            get: { appState.app(for: app.bundleId)?.updateEnabled ?? false },
            set: { value in
                guard var updated = appState.app(for: app.bundleId) else { return }
                updated.updateEnabled = value
                Task { @MainActor in await appState.updateApp(updated) }
            }
        )
    }

    private func hasLocalIPA(_ app: AppItem) -> Bool {
        guard let local = appState.localApps[app.bundleId], !local.ipaPath.isEmpty else { return false }
        return FileManager.default.fileExists(atPath: local.ipaPath)
    }

    @MainActor
    private func performInject() async {
        guard let app = app else { return }
        do {
            let url = try await appState.inject(app: app)
            lastInjectedURL = url
            showInjectDone = true
            appState.showToast("注入完成")
        } catch {
            appState.showToast("注入失败：\(error.localizedDescription)", error: true)
        }
    }
}

// MARK: - 应用设置

@MainActor
struct AppSettingsSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let app: AppItem

    @State private var name: String
    @State private var version: String
    @State private var build: String
    @State private var channel: String
    @State private var remark: String
    @State private var saving = false

    init(app: AppItem) {
        self.app = app
        _name = State(initialValue: app.name)
        _version = State(initialValue: app.version)
        _build = State(initialValue: app.build)
        _channel = State(initialValue: app.channel)
        _remark = State(initialValue: app.remark)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("应用信息") {
                    LabeledContent("Bundle ID", value: app.bundleId)
                    TextField("应用名称", text: $name)
                    TextField("版本号", text: $version)
                    TextField("Build", text: $build)
                    TextField("渠道", text: $channel)
                    TextField("备注", text: $remark, axis: .vertical)
                        .lineLimit(2...4)
                }
                Section {
                    Text("Bundle ID 是云端配置的关联键，创建后不可修改。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("应用设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(saving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func save() {
        var updated = app
        updated.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.version = version.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.build = build.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedChannel = channel.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.channel = trimmedChannel.isEmpty ? "default" : trimmedChannel
        updated.remark = remark.trimmingCharacters(in: .whitespacesAndNewlines)
        saving = true
        Task { @MainActor in
            await appState.updateApp(updated)
            saving = false
            dismiss()
        }
    }
}
