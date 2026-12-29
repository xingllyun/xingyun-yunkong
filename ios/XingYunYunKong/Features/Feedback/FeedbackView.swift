import SwiftUI
import PhotosUI

extension UIImage {
    /// 压缩为 JPEG（最长边不超过 maxDimension）
    func xyCompressedJPEG(maxDimension: CGFloat = 1600, quality: CGFloat = 0.72) -> Data? {
        let maxSide = max(size.width, size.height)
        guard maxSide > 0 else { return nil }
        let scale = min(1, maxDimension / maxSide)
        let targetSize = CGSize(width: max(1, floor(size.width * scale)), height: max(1, floor(size.height * scale)))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let resized = renderer.image { _ in
            draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return resized.jpegData(compressionQuality: quality)
    }
}

@MainActor
struct FeedbackView: View {
    @EnvironmentObject private var appState: AppState

    @State private var type = "bug"
    @State private var content = ""
    @State private var contact = ""
    @State private var images: [UIImage] = []
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var submitting = false
    @State private var errorMessage: String?
    @State private var showSuccessAlert = false
    @State private var lastTicketNo = ""

    @State private var list: [FeedbackItem] = []
    @State private var listLoading = true
    @State private var listError: String?
    @State private var contactInitialized = false

    private let typeOptions: [AnnouncementOption] = [
        AnnouncementOption(id: "bug", name: "Bug"),
        AnnouncementOption(id: "feature", name: "功能建议"),
        AnnouncementOption(id: "other", name: "其他"),
    ]

    var body: some View {
        Form {
            composeSection
            listSection
        }
        .navigationTitle("问题反馈")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if !contactInitialized {
                contactInitialized = true
                contact = appState.user?.email ?? ""
            }
            Task { @MainActor in await loadList() }
        }
        .onChange(of: pickerItems) { items in
            guard !items.isEmpty else { return }
            Task { @MainActor in await loadPickedImages(items) }
        }
        .alert("提交成功", isPresented: $showSuccessAlert) {
            Button("好的", role: .cancel) {}
        } message: {
            Text("反馈单号：\(lastTicketNo)\n我们会在后台处理并回复，可在「我的反馈」中查看进度与回复。")
        }
    }

    // MARK: - 提交表单

    @ViewBuilder
    private var composeSection: some View {
        Section {
            Picker("反馈类型", selection: $type) {
                ForEach(typeOptions) { option in
                    Text(option.name).tag(option.id)
                }
            }
            .pickerStyle(.segmented)

            ZStack(alignment: .topLeading) {
                if content.isEmpty {
                    Text("请详细描述遇到的问题或建议（必填，最多 2000 字）")
                        .font(.subheadline)
                        .foregroundColor(.secondary.opacity(0.7))
                        .padding(.top, 8)
                        .padding(.leading, 5)
                }
                TextEditor(text: $content)
                    .font(.subheadline)
                    .frame(minHeight: 130)
                    .scrollContentBackground(.hidden)
                    .onChange(of: content) { value in
                        if value.count > 2000 {
                            content = String(value.prefix(2000))
                        }
                    }
            }
            HStack {
                Spacer()
                Text("\(content.count)/2000")
                    .font(.caption2)
                    .foregroundColor(content.count > 1800 ? .red : .secondary)
            }

            TextField("联系方式（默认登录邮箱）", text: $contact)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            if !images.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(Array(images.enumerated()), id: \.offset) { index, image in
                            ZStack(alignment: .topTrailing) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 76, height: 76)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                Button {
                                    images.remove(at: index)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 18))
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, Color.black.opacity(0.6))
                                }
                                .buttonStyle(.plain)
                                .offset(x: 6, y: -6)
                            }
                        }
                    }
                    .padding(.top, 6)
                    .padding(.trailing, 6)
                }
            }

            PhotosPicker(
                selection: $pickerItems,
                maxSelectionCount: max(1, 3 - images.count),
                matching: .images
            ) {
                Label("添加图片（\(images.count)/3，从相册选择）", systemImage: "photo.on.rectangle")
                    .foregroundColor(images.count >= 3 ? .secondary : .brand)
            }
            .disabled(images.count >= 3)

            if let errorMessage = errorMessage {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill").font(.footnote)
                    Text(errorMessage)
                        .font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .foregroundColor(.red)
            }

            Button {
                submit()
            } label: {
                HStack(spacing: 8) {
                    Spacer()
                    if submitting { ProgressView().tint(.white) }
                    Text(submitting ? "正在提交…" : "提交反馈")
                        .font(.headline)
                    Spacer()
                }
                .padding(.vertical, 10)
                .foregroundColor(.white)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(submitting ? Color.brand.opacity(0.6) : Color.brand)
                )
            }
            .buttonStyle(.plain)
            .disabled(submitting)
        } header: {
            Text("提交反馈")
        } footer: {
            Text("图片最多 3 张，选择后会压缩为 JPEG 再上传；提交成功后会生成反馈单号。")
        }
    }

    // MARK: - 我的反馈

    @ViewBuilder
    private var listSection: some View {
        Section {
            if listLoading && list.isEmpty {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
            } else if let listError = listError, list.isEmpty {
                VStack(spacing: 8) {
                    Text(listError)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    Button("重试") {
                        Task { @MainActor in await loadList() }
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity)
            } else if list.isEmpty {
                Text("暂无反馈记录")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } else {
                ForEach(list) { item in
                    NavigationLink {
                        FeedbackDetailView(feedbackId: item.id)
                    } label: {
                        feedbackRow(item)
                    }
                }
            }
        } header: {
            Text("我的反馈")
        } footer: {
            Text("有新回复时会显示红点，点击查看详情后自动标记为已读。")
        }
    }

    private func feedbackRow(_ item: FeedbackItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                StatusBadge(text: item.typeName, color: .brand)
                StatusBadge(text: item.statusName, color: statusColor(item.status))
                if item.hasNewReply {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 8, height: 8)
                }
                Spacer()
                Text(item.createdAt)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            Text(item.content)
                .font(.subheadline)
                .foregroundColor(.primary)
                .lineLimit(2)
            HStack {
                Text(item.ticketNo)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Spacer()
                if item.replyCount > 0 {
                    Label("\(item.replyCount) 条回复", systemImage: "bubble.left")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "pending": return .orange
        case "processing": return .blue
        case "replied": return .brand
        default: return .secondary
        }
    }

    // MARK: - 操作

    @MainActor
    private func loadPickedImages(_ items: [PhotosPickerItem]) async {
        for item in items {
            if images.count >= 3 { break }
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data) {
                images.append(image)
            }
        }
        pickerItems = []
    }

    @MainActor
    private func loadList() async {
        if list.isEmpty { listLoading = true }
        defer { listLoading = false }
        do {
            let payload = try await APIClient.shared.fetchFeedbackList()
            list = payload.list
            listError = nil
        } catch {
            listError = xyErrorText(error)
        }
    }

    private func submit() {
        guard !submitting else { return }
        errorMessage = nil
        let trimmedContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedContent.isEmpty else {
            errorMessage = "请填写反馈内容"
            return
        }
        guard trimmedContent.count <= 2000 else {
            errorMessage = "反馈内容最多 2000 字"
            return
        }
        let trimmedContact = contact.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedContact.isEmpty else {
            errorMessage = "请填写联系方式"
            return
        }
        var payloads: [Data] = []
        for image in images {
            if let data = image.xyCompressedJPEG() {
                payloads.append(data)
            }
        }
        submitting = true
        let typeValue = type
        Task { @MainActor in
            do {
                let result = try await APIClient.shared.createFeedback(
                    type: typeValue, content: trimmedContent, contact: trimmedContact, images: payloads
                )
                lastTicketNo = result.ticketNo
                showSuccessAlert = true
                content = ""
                images = []
                pickerItems = []
                await loadList()
            } catch {
                errorMessage = xyErrorText(error)
            }
            submitting = false
        }
    }
}

// MARK: - 反馈详情

@MainActor
struct FeedbackDetailView: View {
    let feedbackId: Int

    @State private var detail: FeedbackDetail?
    @State private var loading = true
    @State private var errorText: String?

    var body: some View {
        Group {
            if let detail = detail {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        headerCard(detail)
                        contentCard(detail)
                        if !detail.images.isEmpty {
                            imagesCard(detail)
                        }
                        repliesCard(detail)
                    }
                    .padding(16)
                }
                .background(Color(.systemGroupedBackground))
                .refreshable { await load() }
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
        .navigationTitle("反馈详情")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func headerCard(_ detail: FeedbackDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                StatusBadge(text: typeName(detail.type), color: .brand)
                StatusBadge(text: statusName(detail.status), color: statusColor(detail.status))
                if detail.hasNewReply {
                    StatusBadge(text: "新回复", color: .red)
                }
                Spacer()
            }
            Text(detail.ticketNo)
                .font(.subheadline.weight(.semibold))
                .textSelection(.enabled)
            Text("提交于 \(detail.createdAt)　更新于 \(detail.updatedAt)")
                .font(.caption)
                .foregroundColor(.secondary)
            Text("联系方式：\(detail.contact)")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func contentCard(_ detail: FeedbackDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("反馈内容")
                .font(.caption)
                .foregroundColor(.secondary)
            Text(detail.content)
                .font(.subheadline)
                .foregroundColor(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func imagesCard(_ detail: FeedbackDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("图片")
                .font(.caption)
                .foregroundColor(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(detail.images.enumerated()), id: \.offset) { _, image in
                        if let url = absoluteURL(image.url) {
                            AsyncImage(url: url) { phase in
                                if let image = phase.image {
                                    image.resizable().scaledToFill()
                                } else {
                                    Color(.tertiarySystemFill)
                                }
                            }
                            .frame(width: 120, height: 120)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func repliesCard(_ detail: FeedbackDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("管理员回复（\(detail.replies.count)）")
                .font(.caption)
                .foregroundColor(.secondary)
            if detail.replies.isEmpty {
                Text("暂无回复，管理员回复后会显示在这里。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } else {
                ForEach(detail.replies) { reply in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: "person.crop.circle.fill")
                                .foregroundColor(.brand)
                            Text("星云云控")
                                .font(.caption.weight(.semibold))
                            Spacer()
                            Text(reply.createdAt)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        Text(reply.content)
                            .font(.subheadline)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                    .padding(12)
                    .background(Color.brand.opacity(0.07))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func typeName(_ type: String) -> String {
        switch type {
        case "bug": return "Bug"
        case "feature": return "功能建议"
        default: return "其他"
        }
    }

    private func statusName(_ status: String) -> String {
        switch status {
        case "pending": return "待处理"
        case "processing": return "处理中"
        case "replied": return "已回复"
        case "closed": return "已关闭"
        default: return status
        }
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "pending": return .orange
        case "processing": return .blue
        case "replied": return .brand
        default: return .secondary
        }
    }

    @MainActor
    private func load() async {
        loading = true
        defer { loading = false }
        do {
            detail = try await APIClient.shared.fetchFeedback(id: feedbackId)
            errorText = nil
        } catch {
            errorText = xyErrorText(error)
        }
    }
}
