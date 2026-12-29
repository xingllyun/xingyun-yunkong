import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct SoftwareManagementView: View {
    @EnvironmentObject private var appState: AppState
    @Binding var path: [Route]

    @State private var search = ""
    @State private var showNewApp = false
    @State private var showImporter = false
    @State private var showAddDialog = false
    @State private var deleteTarget: AppItem?
    @State private var showDeleteConfirm = false
    @State private var importText: String?

    private var filtered: [AppItem] {
        let keyword = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !keyword.isEmpty else { return appState.apps }
        return appState.apps.filter {
            $0.name.lowercased().contains(keyword)
                || $0.bundleId.lowercased().contains(keyword)
                || $0.remark.lowercased().contains(keyword)
        }
    }

    var body: some View {
        Group {
            if appState.apps.isEmpty {
                emptyState
            } else {
                List {
                    Section {
                        summaryGrid
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))

                    Section("应用列表（\(filtered.count)）") {
                        if filtered.isEmpty {
                            Text("没有找到匹配「\(search)」的应用")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        } else {
                            ForEach(filtered) { app in
                                row(app)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索名称、Bundle ID、备注")
                .refreshable { await appState.loadApps() }
            }
        }
        .navigationTitle("软件管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showAddDialog = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("添加应用")
            }
        }
        .overlay(alignment: .top) {
            if let text = importText {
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
        .confirmationDialog("添加应用", isPresented: $showAddDialog, titleVisibility: .visible) {
            Button("导入 IPA 文件") { showImporter = true }
            Button("新建应用") { showNewApp = true }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("删除应用", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                guard let target = deleteTarget else { return }
                deleteTarget = nil
                Task { @MainActor in
                    await appState.deleteApp(target)
                    appState.showToast("已删除")
                }
            }
            Button("取消", role: .cancel) { deleteTarget = nil }
        } message: {
            Text(deleteTarget.map { "将删除「\($0.name)」及其本地 IPA，云端记录也会一并删除。" } ?? "")
        }
        .sheet(isPresented: $showNewApp) {
            NewAppSheet { app in
                Task { @MainActor in await appState.addApp(app) }
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [HomeView.ipaType], allowsMultipleSelection: true) { result in
            switch result {
            case .failure(let error):
                appState.showToast("选择文件失败：\(error.localizedDescription)", error: true)
            case .success(let urls):
                guard !urls.isEmpty else { return }
                Task { @MainActor in
                    var success = 0
                    for (index, url) in urls.enumerated() {
                        importText = "正在导入 \(index + 1)/\(urls.count)：\(url.lastPathComponent)"
                        if (try? await appState.importIPA(from: url)) != nil {
                            success += 1
                        }
                    }
                    importText = nil
                    appState.showToast("已导入 \(success) 个 IPA")
                }
            }
        }
    }

    // MARK: - 子视图

    private var summaryGrid: some View {
        let total = appState.apps.count
        let announcementCount = appState.apps.filter { $0.announcementEnabled }.count
        let updateCount = appState.apps.filter { $0.updateEnabled }.count
        let todayUsers = appState.apps.reduce(0) { $0 + ($1.todayUsers ?? 0) }
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            summaryCard(title: "应用总数", value: "\(total)", icon: "square.stack.3d.up.fill", color: .brand)
            summaryCard(title: "已开启远程公告", value: "\(announcementCount)", icon: "bell.badge.fill", color: .accentPink)
            summaryCard(title: "已开启应用升级", value: "\(updateCount)", icon: "arrow.up.circle.fill", color: .blue)
            summaryCard(title: "今日使用人数合计", value: "\(todayUsers)", icon: "chart.bar.fill", color: .orange)
        }
    }

    private func summaryCard(title: String, value: String, icon: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.footnote)
                .foregroundColor(color)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(color.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                Text(title)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func row(_ app: AppItem) -> some View {
        HStack(spacing: 10) {
            Button {
                path.append(.appConfig(app.bundleId))
            } label: {
                HStack(spacing: 12) {
                    AppIconView(bundleId: app.bundleId, iconUrl: app.iconUrl, size: 46)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.name.isEmpty ? app.bundleId : app.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                        Text(app.bundleId)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        HStack(spacing: 5) {
                            if app.announcementEnabled {
                                StatusBadge(text: "公告", color: .brand)
                            }
                            if app.updateEnabled {
                                StatusBadge(text: "升级", color: .accentPink)
                            }
                            if let users = app.todayUsers {
                                Text("今日 \(users) 人")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    path.append(.appConfig(app.bundleId))
                } label: {
                    Label("应用配置", systemImage: "gearshape")
                }
                Button {
                    toggle(app, announcement: !app.announcementEnabled)
                } label: {
                    Label(app.announcementEnabled ? "关闭远程公告" : "开启远程公告", systemImage: app.announcementEnabled ? "bell.slash" : "bell")
                }
                Button {
                    toggle(app, announcement: app.announcementEnabled, update: !app.updateEnabled)
                } label: {
                    Label(app.updateEnabled ? "关闭应用升级" : "开启应用升级", systemImage: app.updateEnabled ? "arrow.down.circle" : "arrow.up.circle")
                }
                Divider()
                Button(role: .destructive) {
                    deleteTarget = app
                    showDeleteConfirm = true
                } label: {
                    Label("删除", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundColor(.secondary)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
        }
        .padding(.vertical, 2)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color.brand.opacity(0.12))
                    .frame(width: 92, height: 92)
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundColor(.brand)
            }
            Text("还没有应用")
                .font(.headline)
            Text("导入 IPA 或新建应用后，可在这里统一管理远程公告、应用升级与统计。")
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Button {
                showImporter = true
            } label: {
                Label("导入 IPA 文件", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Color.brand)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 32)
    }

    // MARK: - 操作

    private func toggle(_ app: AppItem, announcement: Bool? = nil, update: Bool? = nil) {
        var updated = app
        if let announcement = announcement { updated.announcementEnabled = announcement }
        if let update = update { updated.updateEnabled = update }
        Task { @MainActor in await appState.updateApp(updated) }
    }
}
