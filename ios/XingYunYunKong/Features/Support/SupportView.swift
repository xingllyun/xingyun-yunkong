import SwiftUI

@MainActor
struct SupportView: View {
    @EnvironmentObject private var appState: AppState

    @State private var config: SupportConfig?
    @State private var loading = true
    @State private var loadError: String?
    @State private var selectedPreset: Int? = 5
    @State private var customAmount = ""
    @State private var selectedPayType: String?
    @State private var remark = ""
    @State private var submitting = false
    @State private var errorMessage: String?
    @State private var orders: [SupportOrder] = []
    @State private var showPaySheet = false
    @State private var safariURL: URL?
    @State private var paidOrder: SupportOrder?
    @State private var currentOrderNo: String?
    @State private var pollTask: Task<Void, Never>?

    var body: some View {
        Form {
            if loading && config == nil {
                Section {
                    HStack {
                        Spacer()
                        ProgressView("加载中…")
                        Spacer()
                    }
                }
            } else if let loadError = loadError, config == nil {
                Section {
                    VStack(spacing: 10) {
                        Text(loadError)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                        Button("重试") {
                            Task { @MainActor in await loadAll() }
                        }
                        .buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
            } else if let config = config {
                if !config.enabled {
                    Section {
                        EmptyHintView(icon: "heart.slash", title: "支持作者功能暂未开启", message: "请稍后再试，或联系管理员确认易支付配置。")
                    }
                } else {
                    introSection
                    amountSection(config)
                    payTypeSection(config)
                    remarkSection(config)
                    submitSection(config)
                }
                ordersSection
            }
        }
        .navigationTitle("支持作者")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadAll() }
        .onDisappear { pollTask?.cancel() }
        .sheet(isPresented: $showPaySheet, onDismiss: {
            pollTask?.cancel()
            paidOrder = nil
            safariURL = nil
            showPaySheet = false
        }) {
            if let paid = paidOrder {
                ThankYouView(order: paid) {
                    showPaySheet = false
                }
            } else if let url = safariURL {
                SafariView(url: url)
                    .ignoresSafeArea()
            }
        }
    }

    // MARK: - 子视图

    private var introSection: some View {
        Section {
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    Circle()
                        .fill(Color.accentPink.opacity(0.12))
                        .frame(width: 52, height: 52)
                    Image(systemName: "heart.fill")
                        .font(.title3)
                        .foregroundColor(.accentPink)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("支持星云云控")
                        .font(.headline)
                    Text("感谢你使用星云云控。你的支持将用于服务器、签名服务与后续开发维护，帮助我们持续提供稳定的云注入与自动签名能力。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func amountSection(_ config: SupportConfig) -> some View {
        Section {
            HStack(spacing: 10) {
                ForEach(config.amounts, id: \.self) { value in
                    Button {
                        selectedPreset = value
                        customAmount = ""
                    } label: {
                        Text("¥\(value)")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .foregroundColor(selectedPreset == value ? .white : .brand)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(selectedPreset == value ? Color.brand : Color.brand.opacity(0.1))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            Button {
                selectedPreset = nil
            } label: {
                HStack {
                    Text("自定义金额")
                        .foregroundColor(.primary)
                    Spacer()
                    if selectedPreset == nil {
                        Image(systemName: "checkmark")
                            .font(.body.weight(.semibold))
                            .foregroundColor(.brand)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if selectedPreset == nil {
                HStack(spacing: 8) {
                    Text("¥")
                        .foregroundColor(.secondary)
                    TextField("输入支持金额", text: $customAmount)
                        .keyboardType(.decimalPad)
                    if let amount = amount {
                        Text("实付 ¥\(formatAmount(amount))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
        } header: {
            Text("支持金额")
        } footer: {
            Text("最低支持金额 ¥\(formatAmount(config.minAmount))，金额以服务端订单为准。")
        }
    }

    private func payTypeSection(_ config: SupportConfig) -> some View {
        Section("支付方式") {
            if config.channels.isEmpty {
                Text("后台未配置可用的支付通道，请联系管理员。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } else {
                ForEach(config.channels) { channel in
                    Button {
                        selectedPayType = channel.type
                    } label: {
                        HStack {
                            Image(systemName: channel.type == "alipay" ? "a.circle.fill" : (channel.type == "wxpay" ? "message.circle.fill" : "creditcard.circle.fill"))
                                .foregroundColor(.brand)
                            Text(channel.name)
                                .foregroundColor(.primary)
                            Spacer()
                            if selectedPayType == channel.type {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.brand)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func remarkSection(_ config: SupportConfig) -> some View {
        Section {
            TextField("留言 / 备注（可选）", text: $remark, axis: .vertical)
                .lineLimit(2...4)
                .onChange(of: remark) { value in
                    if value.count > config.remarkMax {
                        remark = String(value.prefix(config.remarkMax))
                    }
                }
        } header: {
            Text("备注")
        } footer: {
            Text("\(remark.count)/\(config.remarkMax) 字，备注会显示在支付订单中。")
        }
    }

    private func submitSection(_ config: SupportConfig) -> some View {
        Section {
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
                submitOrder(config)
            } label: {
                HStack(spacing: 8) {
                    Spacer()
                    if submitting { ProgressView().tint(.white) }
                    Text(submitTitle)
                        .font(.headline)
                    Spacer()
                }
                .padding(.vertical, 10)
                .foregroundColor(.white)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(canSubmit(config) ? Color.brand : Color.gray.opacity(0.45))
                )
            }
            .buttonStyle(.plain)
            .disabled(!canSubmit(config))
        } footer: {
            Text("提交后将打开易支付收银台，支付结果以服务端异步回调为准；返回 App 后会自动轮询订单状态。")
        }
    }

    private var ordersSection: some View {
        Section {
            if orders.isEmpty {
                Text("暂无支持记录")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } else {
                ForEach(orders) { order in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("¥\(order.amount)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.primary)
                            Text(order.payTypeName)
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Spacer()
                            StatusBadge(text: order.statusName, color: statusColor(order.status))
                        }
                        Text(order.orderNo)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        HStack {
                            Text(order.createdAt)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                            if !order.remark.isEmpty {
                                Text("· \(order.remark)")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        } header: {
            HStack {
                Text("我的支持记录")
                Spacer()
                Button("刷新") {
                    Task { @MainActor in await loadOrders() }
                }
                .font(.caption)
            }
        }
    }

    // MARK: - 计算属性

    private var amount: Double? {
        if let preset = selectedPreset {
            return Double(preset)
        }
        let text = customAmount.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Double(text), value > 0 else { return nil }
        return value
    }

    private var submitTitle: String {
        if let amount = amount {
            return "支持 ¥\(formatAmount(amount))"
        }
        return "支持作者"
    }

    private func formatAmount(_ value: Double) -> String {
        if value == value.rounded() {
            return String(format: "%.0f", value)
        }
        return String(format: "%.2f", value)
    }

    private func canSubmit(_ config: SupportConfig) -> Bool {
        guard !submitting, let amount = amount, amount >= max(0.01, config.minAmount) else { return false }
        guard let payType = selectedPayType, config.channels.contains(where: { $0.type == payType }) else { return false }
        return true
    }

    private func statusColor(_ status: String) -> Color {
        switch status {
        case "paid": return .brand
        case "pending": return .orange
        case "refunded": return .red
        default: return .secondary
        }
    }

    // MARK: - 数据

    @MainActor
    private func loadAll() async {
        loading = true
        defer { loading = false }
        do {
            let loaded = try await APIClient.shared.fetchSupportConfig()
            config = loaded
            loadError = nil
            if selectedPayType == nil || !loaded.channels.contains(where: { $0.type == selectedPayType }) {
                selectedPayType = loaded.channels.first?.type
            }
            if let preset = selectedPreset, !loaded.amounts.contains(preset) {
                selectedPreset = loaded.amounts.first
            }
            if remark.count > loaded.remarkMax {
                remark = String(remark.prefix(loaded.remarkMax))
            }
        } catch {
            loadError = xyErrorText(error)
        }
        await loadOrders()
    }

    @MainActor
    private func loadOrders() async {
        if let payload = try? await APIClient.shared.fetchSupportOrders() {
            orders = payload.list
        }
    }

    private func submitOrder(_ config: SupportConfig) {
        guard let amount = amount, let payType = selectedPayType, !submitting else { return }
        guard amount >= max(0.01, config.minAmount) else {
            errorMessage = "最低支持金额为 ¥\(formatAmount(config.minAmount))"
            return
        }
        submitting = true
        errorMessage = nil
        let remarkValue = String(remark.trimmingCharacters(in: .whitespacesAndNewlines).prefix(config.remarkMax))
        Task { @MainActor in
            do {
                let order = try await APIClient.shared.createSupportOrder(amount: amount, payType: payType, remark: remarkValue)
                currentOrderNo = order.orderNo
                paidOrder = nil
                var url = URL(string: order.payUrl)
                if url == nil, let encoded = order.payUrl.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                    url = URL(string: encoded)
                }
                guard let payURL = url else {
                    errorMessage = "支付链接无效，请稍后重试"
                    submitting = false
                    return
                }
                safariURL = payURL
                showPaySheet = true
                startPolling(orderNo: order.orderNo)
                await loadOrders()
            } catch {
                errorMessage = xyErrorText(error)
            }
            submitting = false
        }
    }

    @MainActor
    private func startPolling(orderNo: String) {
        pollTask?.cancel()
        pollTask = Task { @MainActor in
            for _ in 0..<150 {
                if Task.isCancelled { return }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if Task.isCancelled { return }
                guard let order = try? await APIClient.shared.fetchSupportOrder(orderNo: orderNo) else { continue }
                if order.status == "paid" {
                    paidOrder = order
                    await loadOrders()
                    return
                }
                if order.status == "closed" || order.status == "refunded" {
                    return
                }
            }
        }
    }
}

// MARK: - 感谢页

@MainActor
struct ThankYouView: View {
    let order: SupportOrder
    var onClose: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            ZStack {
                Circle()
                    .fill(Color.brand.opacity(0.12))
                    .frame(width: 104, height: 104)
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 46))
                    .foregroundColor(.brand)
            }
            Text("感谢您的支持！")
                .font(.title2.weight(.bold))
            Text("支付已成功，订单已确认。星云云控会继续努力提供更稳定的服务。")
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            VStack(spacing: 6) {
                LabeledContent("订单号", value: order.orderNo)
                LabeledContent("金额", value: "¥\(order.amount)")
                LabeledContent("支付方式", value: order.payTypeName)
                if let paidAt = order.paidAt, !paidAt.isEmpty {
                    LabeledContent("支付时间", value: paidAt)
                }
            }
            .font(.footnote)
            .padding(16)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 24)
            Spacer()
            Button(action: onClose) {
                Text("完成")
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.brand))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
    }
}
