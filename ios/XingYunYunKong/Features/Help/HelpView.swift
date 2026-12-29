import SwiftUI

@MainActor
struct HelpView: View {
    @State private var items: [HelpItem] = []
    @State private var search = ""
    @State private var loading = true
    @State private var errorText: String?

    private var filtered: [HelpItem] {
        let keyword = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !keyword.isEmpty else { return items }
        return items.filter {
            $0.title.lowercased().contains(keyword) || $0.category.lowercased().contains(keyword)
        }
    }

    private var categories: [String] {
        var result: [String] = []
        for item in filtered where !result.contains(item.category) {
            result.append(item.category)
        }
        return result
    }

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
                EmptyHintView(icon: "book", title: "暂无使用说明", message: "管理员发布使用说明后会显示在这里。")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    if filtered.isEmpty {
                        Text("没有找到匹配「\(search)」的文档")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                    ForEach(categories, id: \.self) { category in
                        Section(category.isEmpty ? "文档" : category) {
                            ForEach(filtered.filter { $0.category == category }) { item in
                                NavigationLink {
                                    HelpDetailView(item: item)
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "doc.text")
                                            .font(.footnote)
                                            .foregroundColor(.brand)
                                        Text(item.title)
                                            .font(.subheadline)
                                            .lineLimit(2)
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .refreshable { await load() }
                .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索文档标题")
            }
        }
        .navigationTitle("使用说明")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    @MainActor
    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let payload = try await APIClient.shared.fetchHelpList()
            items = payload.list
            errorText = nil
        } catch {
            errorText = xyErrorText(error)
        }
    }
}

@MainActor
struct HelpDetailView: View {
    let item: HelpItem

    @State private var detail: HelpDetail?
    @State private var loading = true
    @State private var errorText: String?

    var body: some View {
        Group {
            if let detail = detail {
                HTMLContentView(html: detail.contentHtml)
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
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    @MainActor
    private func load() async {
        loading = true
        defer { loading = false }
        do {
            detail = try await APIClient.shared.fetchHelp(id: item.id)
            errorText = nil
        } catch {
            errorText = xyErrorText(error)
        }
    }
}
