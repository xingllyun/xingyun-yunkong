import SwiftUI

@MainActor
struct AppStatsView: View {
    @EnvironmentObject private var appState: AppState
    @Binding var path: [Route]

    @State private var apps: [AppItem] = []
    @State private var search = ""
    @State private var loading = false
    @State private var errorText: String?
    @State private var showNewApp = false
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollView {
                LazyVStack(spacing: 12) {
                    InfoBanner(text: "使用人数统计数据存在延迟，按天统计唯一设备，不是请求次数。")
                        .padding(.horizontal, 16)

                    if loading && apps.isEmpty {
                        ProgressView("加载中…")
                            .padding(.top, 50)
                    } else if let errorText = errorText, apps.isEmpty {
                        errorState(errorText)
                    } else if apps.isEmpty {
                        EmptyHintView(
                            icon: "chart.bar.xaxis",
                            title: "暂无统计数据",
                            message: "导入或新建应用后，注入客户端每次启动都会上报一次设备统计。"
                        )
                    } else {
                        ForEach(apps) { app in
                            card(app)
                        }
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 96)
            }
            .background(Color(.systemGroupedBackground))
            .refreshable { await reload() }

            fab
        }
        .navigationTitle("应用统计")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索名称、备注、包名")
        .onChange(of: search) { _ in
            searchTask?.cancel()
            searchTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 350_000_000)
                if Task.isCancelled { return }
                await reload()
            }
        }
        .task { await reload() }
        .sheet(isPresented: $showNewApp) {
            NewAppSheet { app in
                Task { @MainActor in
                    await appState.addApp(app)
                    await reload()
                }
            }
        }
    }

    // MARK: - 子视图

    private func card(_ app: AppItem) -> some View {
        Button {
            path.append(.appConfig(app.bundleId))
        } label: {
            HStack(spacing: 12) {
                AppIconView(bundleId: app.bundleId, iconUrl: app.iconUrl, size: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title(app))
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text(app.bundleId)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(app.remark.isEmpty ? "暂无备注..." : app.remark)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(app.todayUsers ?? 0)")
                        .font(.title3.weight(.bold))
                        .foregroundColor(.brand)
                        .monospacedDigit()
                    Text("今日使用")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: Color.black.opacity(0.04), radius: 6, x: 0, y: 2)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .contextMenu {
            Button {
                path.append(.appConfig(app.bundleId))
            } label: {
                Label("应用配置", systemImage: "gearshape")
            }
            Button {
                Task { @MainActor in
                    await appState.loadApps()
                    await reload()
                }
            } label: {
                Label("刷新统计", systemImage: "arrow.clockwise")
            }
        }
    }

    private func title(_ app: AppItem) -> String {
        let name = app.name.isEmpty ? app.bundleId : app.name
        return app.version.isEmpty ? name : "\(name) · \(app.version)"
    }

    private func errorState(_ message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 34))
                .foregroundColor(.secondary)
            Text(message)
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Button("重试") {
                Task { @MainActor in await reload() }
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 50)
        .padding(.horizontal, 32)
    }

    private var fab: some View {
        Menu {
            Button {
                Task { @MainActor in await reload() }
            } label: {
                Label("刷新统计", systemImage: "arrow.clockwise")
            }
            Button {
                Task { @MainActor in
                    await appState.loadApps()
                    await reload()
                }
            } label: {
                Label("同步服务器应用", systemImage: "arrow.triangle.2.circlepath")
            }
            Button {
                showNewApp = true
            } label: {
                Label("新建应用", systemImage: "plus")
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 52, height: 52)
                .background(Circle().fill(Color.accentPink))
                .shadow(color: Color.black.opacity(0.22), radius: 8, x: 0, y: 4)
        }
        .padding(.trailing, 20)
        .padding(.bottom, 22)
    }

    // MARK: - 数据

    @MainActor
    private func reload() async {
        loading = true
        defer { loading = false }
        do {
            let keyword = search.trimmingCharacters(in: .whitespacesAndNewlines)
            let payload = try await APIClient.shared.fetchStatsApps(search: keyword)
            apps = payload.list
            if let date = payload.date {
                appState.statsDate = date
            }
            errorText = nil
        } catch {
            errorText = xyErrorText(error)
        }
    }
}
