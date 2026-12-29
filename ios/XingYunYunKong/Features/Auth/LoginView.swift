import SwiftUI
import Combine

@MainActor
struct LoginView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case login = "登录"
        case register = "注册"
        case reset = "重置密码"
        var id: String { rawValue }
    }

    private enum Field: Hashable {
        case email, code, password, confirm
    }

    @EnvironmentObject private var appState: AppState
    @State private var mode: Mode = .login
    @State private var email = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var code = ""
    @State private var isSubmitting = false
    @State private var sendingCode = false
    @State private var countdown = 0
    @State private var errorMessage: String?
    @State private var infoMessage: String?
    @FocusState private var focusedField: Field?

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 22) {
                    header
                    card
                    footer
                }
                .padding(.horizontal, 22)
                .padding(.top, 54)
                .padding(.bottom, 28)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onReceive(timer) { _ in
            if countdown > 0 { countdown -= 1 }
        }
    }

    // MARK: - 子视图

    private var header: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color.brand)
                    .frame(width: 84, height: 84)
                    .shadow(color: Color.brand.opacity(0.35), radius: 14, x: 0, y: 8)
                Image(systemName: "flame.fill")
                    .font(.system(size: 38, weight: .semibold))
                    .foregroundColor(.white)
            }
            Text("星云云控")
                .font(.title.weight(.bold))
            Text("iOS 云注入 · 远程公告 · 自动签名")
                .font(.footnote)
                .foregroundColor(.secondary)
        }
    }

    private var card: some View {
        VStack(spacing: 16) {
            Picker("模式", selection: $mode) {
                ForEach(Mode.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: mode) { _ in
                errorMessage = nil
                infoMessage = nil
            }

            VStack(spacing: 12) {
                fieldBox(icon: "envelope") {
                    TextField("邮箱", text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { focusedField = mode == .login ? .password : .code }
                }

                if mode != .login {
                    HStack(spacing: 10) {
                        fieldBox(icon: "number") {
                            TextField("邮箱验证码（6 位）", text: $code)
                                .keyboardType(.numberPad)
                                .textContentType(.oneTimeCode)
                                .focused($focusedField, equals: .code)
                                .onChange(of: code) { value in
                                    let digits = String(value.filter { $0.isNumber }.prefix(6))
                                    if digits != value { code = digits }
                                }
                        }
                        Button(action: sendCode) {
                            Text(countdown > 0 ? "\(countdown)s" : (sendingCode ? "发送中…" : "获取验证码"))
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(canSendCode ? .white : .secondary)
                                .frame(width: 96, height: 46)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(canSendCode ? Color.brand : Color(.tertiarySystemFill))
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSendCode)
                    }
                }

                fieldBox(icon: "lock") {
                    SecureField(mode == .login ? "密码" : "新密码（至少 8 位，含字母和数字）", text: $password)
                        .textContentType(mode == .login ? .password : .newPassword)
                        .focused($focusedField, equals: .password)
                        .submitLabel(mode == .login ? .go : .next)
                        .onSubmit { if mode == .login { submit() } else { focusedField = .confirm } }
                }

                if mode != .login {
                    fieldBox(icon: "lock.rotation") {
                        SecureField("确认密码", text: $confirmPassword)
                            .textContentType(.newPassword)
                            .focused($focusedField, equals: .confirm)
                            .submitLabel(.done)
                            .onSubmit { submit() }
                    }
                }
            }

            if let errorMessage = errorMessage {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill").font(.footnote)
                    Text(errorMessage).font(.footnote).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .foregroundColor(.red)
            }
            if let infoMessage = infoMessage {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").font(.footnote)
                    Text(infoMessage).font(.footnote).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .foregroundColor(.brand)
            }

            Button(action: submit) {
                HStack(spacing: 8) {
                    if isSubmitting { ProgressView().tint(.white) }
                    Text(submitTitle).font(.headline)
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(isSubmitting ? Color.brand.opacity(0.6) : Color.brand)
                )
            }
            .buttonStyle(.plain)
            .disabled(isSubmitting)

            if mode == .login {
                HStack(spacing: 16) {
                    Button("忘记密码？") { mode = .reset; errorMessage = nil; infoMessage = nil }
                        .font(.footnote)
                        .foregroundColor(.brand)
                    Spacer()
                    Button("没有账号？去注册") { mode = .register; errorMessage = nil; infoMessage = nil }
                        .font(.footnote)
                        .foregroundColor(.brand)
                }
            } else {
                HStack {
                    Spacer()
                    Button("已有账号？去登录") { mode = .login; errorMessage = nil; infoMessage = nil }
                        .font(.footnote)
                        .foregroundColor(.brand)
                }
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
                .shadow(color: Color.black.opacity(0.06), radius: 16, x: 0, y: 6)
        )
    }

    private var footer: some View {
        VStack(spacing: 6) {
            Text("服务器：\(APIClient.shared.serverURL.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: ""))")
                .font(.caption2)
                .foregroundColor(.secondary)
            Text(AppInfo.copyright)
                .font(.caption2)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private func fieldBox<Content: View>(icon: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.footnote)
                .foregroundColor(.secondary)
                .frame(width: 18)
            content()
                .font(.subheadline)
        }
        .padding(.horizontal, 12)
        .frame(height: 46)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(.tertiarySystemFill))
        )
    }

    // MARK: - 计算属性

    private var trimmedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSendCode: Bool {
        countdown == 0 && !sendingCode && !isSubmitting && isValidEmail(trimmedEmail)
    }

    private var submitTitle: String {
        switch mode {
        case .login: return "登录"
        case .register: return "注册并登录"
        case .reset: return "重置密码"
        }
    }

    private func isValidEmail(_ value: String) -> Bool {
        let pattern = "^[A-Z0-9a-z._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}$"
        return value.range(of: pattern, options: .regularExpression) != nil
    }

    private func passwordProblem(_ value: String) -> String? {
        if value.count < 8 { return "密码至少需要 8 位" }
        if value.count > 72 { return "密码不能超过 72 位" }
        let hasLetter = value.rangeOfCharacter(from: .letters) != nil
        let hasDigit = value.rangeOfCharacter(from: .decimalDigits) != nil
        if !hasLetter || !hasDigit { return "密码需要同时包含字母和数字" }
        return nil
    }

    // MARK: - 操作

    private func sendCode() {
        guard canSendCode else { return }
        let emailValue = trimmedEmail
        let purpose = mode == .reset ? "reset_password" : "register"
        sendingCode = true
        errorMessage = nil
        infoMessage = nil
        Task { @MainActor in
            do {
                _ = try await APIClient.shared.sendCode(email: emailValue, purpose: purpose)
                countdown = 60
                infoMessage = "验证码已发送至 \(emailValue)，5 分钟内有效"
                appState.showToast("验证码已发送")
            } catch {
                errorMessage = xyErrorText(error)
            }
            sendingCode = false
        }
    }

    private func submit() {
        guard !isSubmitting else { return }
        errorMessage = nil
        infoMessage = nil
        let emailValue = trimmedEmail
        guard isValidEmail(emailValue) else {
            errorMessage = "请输入正确的邮箱地址"
            return
        }
        if mode != .login {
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
        } else {
            guard !password.isEmpty else {
                errorMessage = "请输入密码"
                return
            }
        }
        isSubmitting = true
        let currentMode = mode
        Task { @MainActor in
            do {
                switch currentMode {
                case .login:
                    try await appState.login(email: emailValue, password: password)
                case .register:
                    try await appState.register(email: emailValue, code: code, password: password)
                case .reset:
                    _ = try await APIClient.shared.resetPassword(email: emailValue, code: code, password: password)
                    mode = .login
                    password = ""
                    confirmPassword = ""
                    code = ""
                    infoMessage = "密码已重置，请使用新密码登录"
                    appState.showToast("密码已重置，请登录")
                }
            } catch {
                errorMessage = xyErrorText(error)
            }
            isSubmitting = false
        }
    }
}
