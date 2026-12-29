import SwiftUI

@MainActor
struct ChangelogView: View {
    @State private var items: [ChangelogItem] = []
    @State private var loading = true
    @State private var errorText: String?

    var body: some View {
        Group {
            if loading && items.isEmpty {
                ProgressView("加载中…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorText = errorText, items.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.system(size: 34))
                        .foregroundColor(.secondary)
                    Text(errorText)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    Button("重试") {
                        Task { @MainActor in await load() }
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal, 32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if items.isEmpty {
                EmptyHintView(icon: "doc.text", title: "暂无更新日志", message: "管理员发布更新日志后会显示在这里。")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(items) { item in
                    NavigationLink {
                        ChangelogDetailView(item: item)
                    } label: {
                        row(item)
                    }
                }
                .listStyle(.insetGrouped)
                .refreshable { await load() }
            }
        }
        .navigationTitle("更新日志")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func row(_ item: ChangelogItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("v\(item.version)")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(.brand)
                if item.pinned {
                    StatusBadge(text: "置顶", color: .accentPink)
                }
                Spacer()
                Text(item.releasedAt)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            Text(item.title)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.primary)
                .lineLimit(2)
            if !item.summary.isEmpty {
                Text(item.summary)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 4)
    }

    @MainActor
    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let payload = try await APIClient.shared.fetchChangelogs()
            items = payload.list
            errorText = nil
        } catch {
            errorText = xyErrorText(error)
        }
    }
}

@MainActor
struct ChangelogDetailView: View {
    let item: ChangelogItem

    @State private var detail: ChangelogDetail?
    @State private var loading = true
    @State private var errorText: String?

    var body: some View {
        Group {
            if let detail = detail {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Text("v\(detail.version)")
                                .font(.title3.weight(.bold))
                                .foregroundColor(.brand)
                            if detail.pinned {
                                StatusBadge(text: "置顶", color: .accentPink)
                            }
                        }
                        Text(detail.title)
                            .font(.headline)
                        Text(detail.releasedAt)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 10)
                    Divider()
                    HTMLContentView(html: detail.contentHtml)
                }
            } else if loading {
                ProgressView("加载中…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 12) {
                    Text(errorText ?? "加载失败")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    Button("重试") {
                        Task { @MainActor in await load() }
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal, 32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("版本 \(item.version)")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    @MainActor
    private func load() async {
        loading = true
        defer { loading = false }
        do {
            detail = try await APIClient.shared.fetchChangelog(id: item.id)
            errorText = nil
        } catch {
            errorText = xyErrorText(error)
        }
    }
}
