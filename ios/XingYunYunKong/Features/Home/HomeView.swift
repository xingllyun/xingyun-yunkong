import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct HomeView: View {
    @EnvironmentObject private var appState: AppState
    @Binding var path: [Route]
    var showSidebar: () -> Void

    @State private var showImportDialog = false
    @State private var showBatchDialog = false
    @State private var showSingleImporter = false
    @State private var showBatchImporter = false
    @State private var showNewAppSheet = false
    @State private var selectionMode = false
    @State private var selected = Set<String>()
    @State private var renameTarget: AppItem?
    @State private var renameText = ""
    @State private var showRenameAlert = false
    @State private var deleteTarget: AppItem?
    @State private var showDeleteConfirm = false
    @State private var showDeleteSelectedConfirm = false
    @State private var importProgressText: String?

    static let ipaType: UTType = UTType(filenameExtension: "ipa") ?? .data

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            List {
                if appState.isLoading && appState.apps.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView("加载中…")
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else if appState.apps.isEmpty {
                    emptyState
                } else {
                    ForEach(appState.apps) { app in
                        row(app)
                    }
                }
            }
            .listStyle(.plain)
            .refreshable { await appState.loadApps() }

            if !selectionMode {
                floatingButtons
            }
        }
        .navigationTitle("云注入")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.brand, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button(action: showSidebar) {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 18, weight: .semibold))
                }
                .accessibilityLabel("打开侧边栏")
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 16) {
                    Button {
                        path.append(.signing)
                    } label: {
                        Image(systemName: "flame.fill")
                    }
                    .accessibilityLabel("云注入签名")
                    Button {
                        path.append(.softwareManagement)
                    } label: {
                        Image(systemName: "square.grid.2x2")
                    }
                    .accessibilityLabel("软件管理")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if selectionMode {
                selectionBar
            }
        }
        .overlay(alignment: .top) {
            if let text = importProgressText {
                HStack(spacing: 8) {
                    ProgressView().tint(.white)
                    Text(text)
                        .font(.footnote)
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color.black.opacity(0.82))
                .clipShape(Capsule())
                .padding(.horizontal, 24)
                .padding(.top, 8)
            }
        }
        .fileImporter(isPresented: $showSingleImporter, allowedContentTypes: [Self.ipaType]) { result in
            handleImport(result)
        }
        .fileImporter(isPresented: $showBatchImporter, allowedContentTypes: [Self.ipaType], allowsMultipleSelection: true) { result in
            handleBatchImport(result)
        }
        .sheet(isPresented: $showNewAppSheet) {
            NewAppSheet { app in
                Task { @MainActor in await appState.addApp(app) }
            }
        }
        .alert("重命名应用", isPresented: $showRenameAlert) {
            TextField("应用名称", text: $renameText)
            Button("取消", role: .cancel) { renameTarget = nil }
            Button("确定") { commitRename() }
        } message: {
            Text("修改应用在列表中显示的名称")
        }
        .confirmationDialog("删除应用", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("删除", role: .destructive) { commitDelete() }
            Button("取消", role: .cancel) { deleteTarget = nil }
        } message: {
            Text(deleteTarget.map { "将删除「\($0.name)」及其本地 IPA，云端记录也会一并删除。" } ?? "")
        }
        .confirmationDialog("删除所选应用", isPresented: $showDeleteSelectedConfirm, titleVisibility: .visible) {
            Button("删除 \(selected.count) 个应用", role: .destructive) { deleteSelected() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将删除所选应用及其本地 IPA，云端记录也会一并删除。")
        }
        .confirmationDialog("导入 IPA", isPresented: $showImportDialog, titleVisibility: .visible) {
            Button("导入 IPA 文件") { showSingleImporter = true }
            Button("新建应用") { showNewAppSheet = true }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("批量操作", isPresented: $showBatchDialog, titleVisibility: .visible) {
            Button("批量导入 IPA") { showBatchImporter = true }
            Button(selectionMode ? "退出多选" : "多选应用") { toggleSelectionMode() }
            Button("取消", role: .cancel) {}
        }
    }

    // MARK: - 子视图

    private var emptyState: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color.brand.opacity(0.12))
                    .frame(width: 92, height: 92)
                Image(systemName: "square.and.arrow.down.on.square")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundColor(.brand)
            }
            Text("导入 IPA 开始")
                .font(.headline)
            Text("选择 .ipa 文件，自动解析应用信息并创建应用")
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Button {
                showSingleImporter = true
            } label: {
                Label("选择 IPA 文件", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Color.brand)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 100)
        .padding(.horizontal, 32)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    @ViewBuilder
    private func row(_ app: AppItem) -> some View {
        Button {
            if selectionMode {
                toggleSelection(app.bundleId)
            } else {
                path.append(.appConfig(app.bundleId))
            }
        } label: {
            HStack(spacing: 14) {
                if selectionMode {
                    Image(systemName: selected.contains(app.bundleId) ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundColor(selected.contains(app.bundleId) ? .brand : .secondary)
                }
                AppIconView(bundleId: app.bundleId, iconUrl: app.iconUrl, size: 52)
                VStack(alignment: .leading, spacing: 4) {
                    Text(app.name.isEmpty ? app.bundleId : app.name)
                        .font(.headline)
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text(app.bundleId)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                if !selectionMode {
                    HStack(spacing: 6) {
                        if app.announcementEnabled {
                            Image(systemName: "bell.badge")
                                .font(.caption)
                                .foregroundColor(.brand)
                        }
                        if app.updateEnabled {
                            Image(systemName: "arrow.up.circle")
                                .font(.caption)
                                .foregroundColor(.brand)
                        }
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.secondary.opacity(0.5))
                }
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                path.append(.appConfig(app.bundleId))
            } label: {
                Label("配置", systemImage: "slider.horizontal.3")
            }
            Button {
                path.append(.signing)
            } label: {
                Label("签名", systemImage: "signature")
            }
            Button {
                renameTarget = app
                renameText = app.name
                showRenameAlert = true
            } label: {
                Label("重命名", systemImage: "pencil")
            }
            Divider()
            Button(role: .destructive) {
                deleteTarget = app
                showDeleteConfirm = true
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                deleteTarget = app
                showDeleteConfirm = true
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private var floatingButtons: some View {
        VStack(spacing: 14) {
            Button {
                showBatchDialog = true
            } label: {
                fabIcon("plus.square.on.square")
            }
            .accessibilityLabel("批量导入或多选")
            Button {
                showImportDialog = true
            } label: {
                fabIcon("plus")
            }
            .accessibilityLabel("导入 IPA 或新建应用")
        }
        .padding(.trailing, 20)
        .padding(.bottom, 22)
    }

    private func fabIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 20, weight: .semibold))
            .foregroundColor(.white)
            .frame(width: 52, height: 52)
            .background(Circle().fill(Color.brand))
            .shadow(color: Color.black.opacity(0.22), radius: 8, x: 0, y: 4)
    }

    private var selectionBar: some View {
        HStack(spacing: 12) {
            Button("全选") {
                selected = Set(appState.apps.map { $0.bundleId })
            }
            .font(.subheadline.weight(.medium))
            Spacer()
            Button(role: .destructive) {
                showDeleteSelectedConfirm = true
            } label: {
                Text("删除所选（\(selected.count)）")
                    .font(.subheadline.weight(.semibold))
            }
            .disabled(selected.isEmpty)
            Spacer()
            Button("完成") {
                toggleSelectionMode()
            }
            .font(.subheadline.weight(.semibold))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) {
            Divider()
        }
    }

    // MARK: - 操作

    private func toggleSelectionMode() {
        selectionMode.toggle()
        selected.removeAll()
    }

    private func toggleSelection(_ bundleId: String) {
        if selected.contains(bundleId) {
            selected.remove(bundleId)
        } else {
            selected.insert(bundleId)
        }
    }

    private func commitRename() {
        guard let target = renameTarget else { return }
        renameTarget = nil
        let name = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            appState.showToast("应用名称不能为空", error: true)
            return
        }
        var updated = target
        updated.name = name
        Task { @MainActor in
            await appState.updateApp(updated)
        }
    }

    private func commitDelete() {
        guard let target = deleteTarget else { return }
        deleteTarget = nil
        Task { @MainActor in
            await appState.deleteApp(target)
            selected.remove(target.bundleId)
            appState.showToast("已删除")
        }
    }

    private func deleteSelected() {
        let targets = appState.apps.filter { selected.contains($0.bundleId) }
        guard !targets.isEmpty else { return }
        Task { @MainActor in
            for app in targets {
                await appState.deleteApp(app)
            }
            selected.removeAll()
            selectionMode = false
            appState.showToast("已删除 \(targets.count) 个应用")
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            appState.showToast("选择文件失败：\(error.localizedDescription)", error: true)
        case .success(let url):
            Task { @MainActor in await importOne(url) }
        }
    }

    @MainActor
    private func importOne(_ url: URL) async {
        importProgressText = "正在导入 \(url.lastPathComponent)…"
        do {
            let app = try await appState.importIPA(from: url)
            importProgressText = nil
            appState.showToast("已导入 \(app.name)")
        } catch {
            importProgressText = nil
            appState.showToast("导入失败：\(error.localizedDescription)", error: true)
        }
    }

    private func handleBatchImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            appState.showToast("选择文件失败：\(error.localizedDescription)", error: true)
        case .success(let urls):
            guard !urls.isEmpty else { return }
            Task { @MainActor in
                var success = 0
                var failed = 0
                for (index, url) in urls.enumerated() {
                    importProgressText = "正在导入 \(index + 1)/\(urls.count)：\(url.lastPathComponent)"
                    do {
                        _ = try await appState.importIPA(from: url)
                        success += 1
                    } catch {
                        failed += 1
                    }
                }
                importProgressText = nil
                if failed == 0 {
                    appState.showToast("已导入 \(success) 个 IPA")
                } else {
                    appState.showToast("成功 \(success) 个，失败 \(failed) 个", error: true)
                }
            }
        }
    }
}

// MARK: - 新建应用

@MainActor
struct NewAppSheet: View {
    @Environment(\.dismiss) private var dismiss
    var onCreate: (AppItem) -> Void

    @State private var bundleId = ""
    @State private var name = ""
    @State private var version = "1.0.0"
    @State private var build = "1"
    @State private var channel = "default"
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("应用信息") {
                    TextField("Bundle ID（必填，如 com.example.app）", text: $bundleId)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("应用名称", text: $name)
                    TextField("版本号", text: $version)
                    TextField("Build", text: $build)
                    TextField("渠道", text: $channel)
                }
                if let errorMessage = errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                }
                Section {
                    Text("新建应用只创建云端配置记录，不会生成 IPA。需要注入请先在主页导入 IPA 文件。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("新建应用")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("创建") { create() }
                        .disabled(bundleId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func create() {
        let trimmedBundle = bundleId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedBundle.contains("."), !trimmedBundle.contains(" ") else {
            errorMessage = "Bundle ID 格式不正确"
            return
        }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedVersion = version.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBuild = build.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedChannel = channel.trimmingCharacters(in: .whitespacesAndNewlines)
        let app = AppItem(
            id: 0,
            bundleId: trimmedBundle,
            name: trimmedName.isEmpty ? trimmedBundle : trimmedName,
            version: trimmedVersion,
            build: trimmedBuild,
            channel: trimmedChannel.isEmpty ? "default" : trimmedChannel,
            announcementEnabled: false,
            updateEnabled: false,
            statsEnabled: true,
            todayUsers: nil
        )
        onCreate(app)
        dismiss()
    }
}
