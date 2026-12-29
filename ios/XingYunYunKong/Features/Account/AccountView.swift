import SwiftUI
import Combine

@MainActor
struct AccountView: View {
    @EnvironmentObject private var appState: AppState

    @State private var serverText = APIClient.shared.serverURL
    @State private var testing = false
    @State private var testResult: String?
    @State private var testOK = false
    @State private var showLogoutConfirm = false
    @State private var showChangePassword = false

    var body: some View {
        Form {
            Section("账户信息") {
                HStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(Color.brand.opacity(0.15))
                            .frame(width: 58, height: 58)
                        Text(String((appState.user?.nickname ?? "星").prefix(1)).uppercased())
                            .font(.title2.weight(.semibold))
                            .foregroundColor(.brand)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(appState.user?.nickname ?? "-")
                            .font(.headline)
                        Text(appState.user?.email ?? "-")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    StatusBadge(
                        text: appState.user?.status == "active" ? "正常" : "已禁用",
                        color: appState.user?.status == "active" ? .brand : .red
                    )
                }
                .padding(.vertical, 4)
                LabeledContent("用户 ID", value: appState.user.map { String($0.id) } ?? "-")
                LabeledContent("注册时间", value: appState.user?.createdAt ?? "-")
                LabeledContent("最近登录", value: appState.user?.lastLoginAt ?? "-")
                LabeledContent("登录状态", value: appState.isLoggedIn ? "已登录" : "未登录")
            }

            Section {
                LabeledContent("服务器地址", value: APIClient.shared.serverURL)
                LabeledContent("API 地址", value: APIClient.shared.serverURL + "/api")
                HStack(spacing: 12) {
                    Button(testing ? "测试中…" : "测试连通性") {
                        Task { @MainActor in
                            testing = true
                            let error = await APIClient.shared.testServerConnection()
                            testing = false
                            testResult = error ?? "连接成功"
                            testOK = error == nil
                            appState.showToast(error == nil ? "连接成功" : (error ?? "连接失败"), error: error != nil)
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(testing)
                    if let testResult = testResult {
                        Text(testResult)
                            .font(.caption)
                            .foregroundColor(testOK ? .brand : .red)
                            .lineLimit(2)
                    }
                }
            } header: {
                Text("服务器")
            } footer: {
                Text("App 启动时检查 Keychain 中的登录 Token，过期会自动退出并回到登录页。")
            }

            Section {
                TextField("https://ios.iocc.uno", text: $serverText)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("保存服务器地址") {
                    saveServer()
                }
                .disabled(serverText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text("切换服务器（自建后台）")
            } footer: {
                Text("默认服务器为 https://ios.iocc.uno。切换服务器后，原服务器上的登录状态与云端应用数据不会迁移，可能需要重新登录。")
            }

            Section("安全") {
                Button {
                    showChangePassword = true
                } label: {
                    Label("通过邮箱验证码修改密码", systemImage: "key")
                        .foregroundColor(.brand)
                }
                .buttonStyle(.plain)
            }

            Section {
                Button(role: .destructive) {
                    showLogoutConfirm = true
                } label: {
                    Text("退出登录")
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            } footer: {
                Text(AppInfo.copyright)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 6)
            }
        }
        .navigationTitle("账户信息")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showChangePassword) {
            ChangePasswordSheet(email: appState.user?.email ?? "")
        }
        .confirmationDialog("退出登录？", isPresented: $showLogoutConfirm, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) {
                Task { @MainActor in
                    await appState.logout()
                    appState.showToast("已退出登录")
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("退出后需要重新使用邮箱和密码登录，本地已导入的 IPA 与证书不会丢失。")
        }
    }

    private func saveServer() {
        let trimmed = serverText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard xyIsValidURL(trimmed) else {
            appState.showToast("服务器地址格式不正确", error: true)
            return
        }
        APIClient.shared.serverURL = trimmed
        serverText = APIClient.shared.serverURL
        testResult = nil
        appState.showToast("服务器地址已保存")
    }
}

// MARK: - 修改密码

@MainActor
struct ChangePasswordSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let email: String

    @State private var code = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var countdown = 0
    @State private var sending = false
    @State private var submitting = false
    @State private var errorMessage: String?
    @State private var infoMessage: String?

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("邮箱", value: email)
                    HStack(spacing: 10) {
                        TextField("6 位邮箱验证码", text: $code)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                            .onChange(of: code) { value in
                                let digits = String(value.filter { $0.isNumber }.prefix(6))
                                if digits != value { code = digits }
                            }
                        Button(countdown > 0 ? "\(countdown)s" : (sending ? "发送中…" : "获取验证码")) {
                            sendCode()
                        }
                        .buttonStyle(.bordered)
                        .disabled(countdown > 0 || sending || email.isEmpty)
                    }
                } header: {
                    Text("验证身份")
                } footer: {
                    if let infoMessage = infoMessage {
                        Text(infoMessage).foregroundColor(.brand)
                    } else {
                        Text("验证码将发送到当前登录邮箱，5 分钟内有效。")
                    }
                }

                Section("设置新密码") {
                    SecureField("新密码（至少 8 位，含字母和数字）", text: $password)
                        .textContentType(.newPassword)
                    SecureField("确认新密码", text: $confirmPassword)
                        .textContentType(.newPassword)
                }

                if let errorMessage = errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                }

                Section {
                    Button {
                        submit()
                    } label: {
                        HStack(spacing: 8) {
                            Spacer()
                            if submitting { ProgressView() }
                            Text(submitting ? "正在提交…" : "重置密码").font(.headline)
                            Spacer()
                        }
                    }
                    .disabled(submitting || email.isEmpty)
                }
            }
            .navigationTitle("修改密码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .onReceive(timer) { _ in
                if countdown > 0 { countdown -= 1 }
            }
        }
    }

    private func passwordProblem(_ value: String) -> String? {
        if value.count < 8 { return "密码至少需要 8 位" }
        if value.count > 72 { return "密码不能超过 72 位" }
        let hasLetter = value.rangeOfCharacter(from: .letters) != nil
        let hasDigit = value.rangeOfCharacter(from: .decimalDigits) != nil
        if !hasLetter || !hasDigit { return "密码需要同时包含字母和数字" }
        return nil
    }

    private func sendCode() {
        guard countdown == 0, !sending, !email.isEmpty else { return }
        sending = true
        errorMessage = nil
        infoMessage = nil
        Task { @MainActor in
            do {
                _ = try await APIClient.shared.sendCode(email: email, purpose: "reset_password")
                countdown = 60
                infoMessage = "验证码已发送，请查收邮箱"
                appState.showToast("验证码已发送")
            } catch {
                errorMessage = xyErrorText(error)
            }
            sending = false
        }
    }

    private func submit() {
        guard !submitting else { return }
        errorMessage = nil
        guard code.count == 6 else {
            errorMessage = "请输入 6 位邮箱验证码"
            return
        }
        if let problem = passwordProblem(password) {
            errorMessage = problem
            return
        }
        guard password == confirmPassword else {
            errorMessage = "两次输入的密码不一致"
            return
        }
        submitting = true
        Task { @MainActor in
            do {
                _ = try await APIClient.shared.resetPassword(email: email, code: code, password: password)
                submitting = false
                appState.showToast("密码已重置，请重新登录")
                dismiss()
                await appState.logout()
            } catch {
                errorMessage = xyErrorText(error)
                submitting = false
            }
        }
    }
}
