import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct SigningView: View {
    @EnvironmentObject private var appState: AppState
    @Binding var path: [Route]

    @StateObject private var certStore = CertificateStore.shared
    @StateObject private var history = SigningHistory.shared

    // 证书
    @State private var showImportSheet = false
    @State private var validity: [String: CertificateValidity] = [:]
    @State private var checkingId: String?

    // 自动签名
    @State private var selectedIPA: URL?
    @State private var selectedCertId: String?
    @State private var modifyBundleId = false
    @State private var modifyDisplayName = false
    @State private var modifyVersion = false
    @State private var modifyBuild = false
    @State private var overrideBundleId = ""
    @State private var overrideDisplayName = ""
    @State private var overrideVersion = ""
    @State private var overrideBuild = ""
    @State private var showIPASourceDialog = false
    @State private var showIPAImporter = false
    @State private var signInProgress = false
    @State private var signResultURL: URL?
    @State private var signError: String?

    // 远程签名
    @State private var remote = RemoteSignConfig.empty
    @State private var remoteLoaded = false
    @State private var testingRemote = false
    @State private var remoteTestMessage: String?

    var body: some View {
        Form {
            certificateSection
            autoSignSection
            remoteSection
            historySection
        }
        .navigationTitle("云注入签名")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            loadRemote()
            if selectedCertId == nil {
                selectedCertId = certStore.defaultCertificate?.id
            }
        }
        .sheet(isPresented: $showImportSheet) {
            CertificateImportSheet()
        }
        .fileImporter(isPresented: $showIPAImporter, allowedContentTypes: [HomeView.ipaType]) { result in
            handleIPAFile(result)
        }
        .confirmationDialog("选择 IPA 来源", isPresented: $showIPASourceDialog, titleVisibility: .visible) {
            Button("从文件选择") { showIPAImporter = true }
            ForEach(localCandidates) { candidate in
                Button(candidate.title) {
                    setSelectedIPA(candidate.url)
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("可以选择刚注入的未签名 IPA，或任意其他 IPA 文件。")
        }
    }

    // MARK: - 证书管理

    @ViewBuilder
    private var certificateSection: some View {
        Section {
            Button {
                showImportSheet = true
            } label: {
                Label("导入证书（.p12 + 密码 + .mobileprovision）", systemImage: "plus.circle.fill")
                    .foregroundColor(.brand)
            }
            .buttonStyle(.plain)

            if certStore.certificates.isEmpty {
                Text("尚未导入证书。支持自备 Apple 开发者证书或企业证书，证书与描述文件仅保存在本机。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } else {
                ForEach(certStore.certificates) { cert in
                    certificateRow(cert)
                }
            }
        } header: {
            Text("证书管理")
        } footer: {
            Text("有效性检查会先做本地检查（Team ID、到期时间），再尝试连接 Apple 官方服务器进行 OCSP / CRL 在线校验。")
        }
    }

    private func certificateRow(_ cert: CertificateRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(cert.name.isEmpty ? "未命名证书" : cert.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if cert.isDefault {
                    StatusBadge(text: "默认", color: .brand)
                }
                if cert.expiry < Date() || cert.profileExpiry < Date() {
                    StatusBadge(text: "已过期", color: .red)
                } else {
                    StatusBadge(text: "有效", color: .green)
                }
                Spacer(minLength: 0)
            }
            Text("Team ID：\(cert.teamId.isEmpty ? "-" : cert.teamId)")
                .font(.caption)
                .foregroundColor(.secondary)
            Text("证书到期：\(cert.expiry.dayString)　描述文件到期：\(cert.profileExpiry.dayString)")
                .font(.caption)
                .foregroundColor(.secondary)
            Text("描述文件：\(cert.profileName.isEmpty ? "-" : cert.profileName)（\(cert.appIdPattern)）")
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(2)
            if let result = validity[cert.id] {
                Text(result.summary)
                    .font(.caption)
                    .foregroundColor(result.isValid ? .brand : .red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 14) {
                if !cert.isDefault {
                    Button("设为默认") {
                        certStore.setDefault(cert)
                        appState.showToast("已设为默认证书")
                    }
                    .font(.caption.weight(.medium))
                    .foregroundColor(.brand)
                }
                Button(checkingId == cert.id ? "检查中…" : "检查有效性") {
                    Task { @MainActor in
                        checkingId = cert.id
                        let result = await certStore.validity(for: cert)
                        validity[cert.id] = result
                        checkingId = nil
                    }
                }
                .font(.caption.weight(.medium))
                .foregroundColor(.brand)
                .disabled(checkingId == cert.id)
                Spacer()
                Button(role: .destructive) {
                    certStore.delete(cert)
                    validity.removeValue(forKey: cert.id)
                    if selectedCertId == cert.id {
                        selectedCertId = certStore.defaultCertificate?.id
                    }
                    appState.showToast("已删除证书")
                } label: {
                    Text("删除").font(.caption.weight(.medium))
                }
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }

    // MARK: - 自动签名

    private var autoSignSection: some View {
        Section {
            Button {
                showIPASourceDialog = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "doc.zipper")
                        .foregroundColor(.brand)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(selectedIPA?.lastPathComponent ?? "选择 IPA 文件")
                            .foregroundColor(selectedIPA == nil ? .secondary : .primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if selectedIPA != nil {
                            Text("点击可重新选择刚注入的 IPA 或任意 IPA")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .buttonStyle(.plain)

            if certStore.certificates.isEmpty {
                Text("请先导入证书")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } else if remote.enabled {
                Text("已启用远程签名，将使用远程签名 API 完成签名，无需选择本地证书。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } else {
                Picker("签名证书", selection: $selectedCertId) {
                    ForEach(certStore.certificates) { cert in
                        Text(cert.isDefault ? "\(cert.name)（默认）" : cert.name)
                            .tag(Optional(cert.id))
                    }
                }
            }

            Group {
                Toggle("修改 Bundle ID", isOn: $modifyBundleId)
                if modifyBundleId {
                    TextField("新 Bundle ID", text: $overrideBundleId)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Toggle("修改显示名", isOn: $modifyDisplayName)
                if modifyDisplayName {
                    TextField("新显示名", text: $overrideDisplayName)
                }
                Toggle("修改版本号", isOn: $modifyVersion)
                if modifyVersion {
                    TextField("新版本号", text: $overrideVersion)
                }
                Toggle("修改 Build", isOn: $modifyBuild)
                if modifyBuild {
                    TextField("新 Build", text: $overrideBuild)
                }
            }

            Button {
                startSigning()
            } label: {
                HStack(spacing: 8) {
                    Spacer()
                    if signInProgress {
                        ProgressView().tint(.white)
                    }
                    Text(signInProgress ? "正在签名…" : (remote.enabled ? "开始远程签名" : "开始签名"))
                        .font(.headline)
                    Spacer()
                }
                .padding(.vertical, 10)
                .foregroundColor(.white)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(canSign ? Color.brand : Color.gray.opacity(0.45))
                )
            }
            .buttonStyle(.plain)
            .disabled(!canSign)

            if let signError = signError {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.footnote)
                    Text(signError)
                        .font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .foregroundColor(.red)
            }

            if let signResultURL = signResultURL {
                VStack(alignment: .leading, spacing: 8) {
                    Label("签名成功", systemImage: "checkmark.seal.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.brand)
                    Text(signResultURL.lastPathComponent)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    ShareLink(item: signResultURL) {
                        Label("分享 / 导出 IPA", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.brand)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text("自动签名")
        } footer: {
            Text("本地签名由 ZSign 完成，输出到 Documents/Exports/<原文件名>-signed.ipa，并校验 _CodeSignature、embedded.mobileprovision 与 LC_CODE_SIGNATURE。")
        }
    }

    // MARK: - 远程签名 API

    private var remoteSection: some View {
        Section {
            TextField("API 地址，如 https://sign.example.com", text: $remote.baseUrl)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("API Key", text: $remote.apiKey)
            HStack {
                Text("超时（秒）")
                Spacer()
                TextField("120", value: $remote.timeout, format: .number)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 80)
            }
            Toggle("启用远程签名", isOn: $remote.enabled)
            HStack(spacing: 12) {
                Button(testingRemote ? "测试中…" : "测试连接") {
                    Task { @MainActor in
                        testingRemote = true
                        let error = await SigningService.shared.testRemote(
                            baseUrl: remote.baseUrl, apiKey: remote.apiKey, timeout: remote.timeout
                        )
                        testingRemote = false
                        remoteTestMessage = error ?? "连接成功"
                        appState.showToast(error == nil ? "连接成功" : (error ?? "连接失败"), error: error != nil)
                    }
                }
                .buttonStyle(.bordered)
                .disabled(testingRemote || remote.baseUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if let remoteTestMessage = remoteTestMessage {
                    Text(remoteTestMessage)
                        .font(.caption)
                        .foregroundColor(remoteTestMessage == "连接成功" ? .brand : .red)
                        .lineLimit(2)
                }
            }
        } header: {
            Text("远程签名 API")
        } footer: {
            Text("POST {API 地址}/sign，Bearer API Key，multipart 上传 ipa、bundle_id、version、build、cert_id；返回 download_url 或 IPA 二进制。API Key 仅保存在本机 Keychain。")
        }
        .onChange(of: remote) { _ in
            guard remoteLoaded else { return }
            saveRemote()
        }
    }

    // MARK: - 签名记录

    private var historySection: some View {
        Section {
            if history.records.isEmpty {
                Text("暂无签名记录")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } else {
                ForEach(history.records) { record in
                    historyRow(record)
                }
            }
        } header: {
            Text("签名记录")
        } footer: {
            Text("最多保留最近 50 条签名记录，输出文件保存在 Documents/Exports。")
        }
    }

    private func historyRow(_ record: SignRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: record.success ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundColor(record.success ? .brand : .red)
                    .font(.footnote)
                Text(record.ipaName)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                Text(record.success ? "成功" : "失败")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(record.success ? .brand : .red)
            }
            Text("\(record.date.displayString) · \(record.certificateName)")
                .font(.caption)
                .foregroundColor(.secondary)
            if record.success {
                if FileManager.default.fileExists(atPath: record.outputPath) {
                    HStack(spacing: 16) {
                        ShareLink(item: URL(fileURLWithPath: record.outputPath)) {
                            Label("重新导出", systemImage: "square.and.arrow.up")
                                .font(.caption.weight(.medium))
                        }
                        Button(role: .destructive) {
                            history.remove(record)
                        } label: {
                            Text("删除").font(.caption.weight(.medium))
                        }
                    }
                    .buttonStyle(.borderless)
                } else {
                    HStack(spacing: 16) {
                        Text("文件已不存在")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Button(role: .destructive) {
                            history.remove(record)
                        } label: {
                            Text("删除").font(.caption.weight(.medium))
                        }
                        .buttonStyle(.borderless)
                    }
                }
            } else {
                Text(record.message)
                    .font(.caption)
                    .foregroundColor(.red)
                    .lineLimit(3)
                Button(role: .destructive) {
                    history.remove(record)
                } label: {
                    Text("删除").font(.caption.weight(.medium))
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: - 计算属性

    private struct IPACandidate: Identifiable {
        let id: String
        let title: String
        let url: URL
    }

    private var localCandidates: [IPACandidate] {
        appState.apps.compactMap { app in
            guard let local = appState.localApps[app.bundleId],
                  let injected = local.injectedPath,
                  FileManager.default.fileExists(atPath: injected) else {
                return nil
            }
            return IPACandidate(
                id: app.bundleId,
                title: "刚注入：\(app.name.isEmpty ? app.bundleId : app.name)",
                url: URL(fileURLWithPath: injected)
            )
        }
    }

    private var canSign: Bool {
        guard selectedIPA != nil, !signInProgress else { return false }
        if remote.enabled {
            return !remote.baseUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !remote.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return selectedCertId != nil || certStore.defaultCertificate != nil
    }

    // MARK: - 操作

    private func handleIPAFile(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let error):
            appState.showToast("选择文件失败：\(error.localizedDescription)", error: true)
        case .success(let url):
            Task { @MainActor in await adoptIPA(url) }
        }
    }

    @MainActor
    private func adoptIPA(_ url: URL) async {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            let directory = support.appendingPathComponent("InputIPAs", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let destination = directory.appendingPathComponent(url.lastPathComponent)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: url, to: destination)
            setSelectedIPA(destination)
        } catch {
            appState.showToast("无法读取 IPA：\(error.localizedDescription)", error: true)
        }
    }

    private func setSelectedIPA(_ url: URL) {
        selectedIPA = url
        signResultURL = nil
        signError = nil
        if let info = try? IPAInspector.inspect(ipaURL: url) {
            overrideBundleId = info.bundleId
            overrideDisplayName = info.name
            overrideVersion = info.version
            overrideBuild = info.build
        }
        if selectedCertId == nil {
            selectedCertId = certStore.defaultCertificate?.id
        }
    }

    private func startSigning() {
        guard let ipaURL = selectedIPA, !signInProgress else { return }
        signError = nil
        signResultURL = nil
        let bundleId = modifyBundleId ? overrideBundleId.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let displayName = modifyDisplayName ? overrideDisplayName.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let version = modifyVersion ? overrideVersion.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let build = modifyBuild ? overrideBuild.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let useRemote = remote.enabled
        signInProgress = true
        Task { @MainActor in
            defer { signInProgress = false }
            let certName = useRemote ? "远程签名" : (certStore.certificates.first(where: { $0.id == selectedCertId })?.name ?? certStore.defaultCertificate?.name ?? "-")
            do {
                let output: URL
                if useRemote {
                    let info = try? IPAInspector.inspect(ipaURL: ipaURL)
                    output = try await SigningService.shared.signRemote(
                        ipaURL: ipaURL,
                        baseUrl: remote.baseUrl,
                        apiKey: remote.apiKey,
                        timeout: remote.timeout,
                        bundleId: bundleId.isEmpty ? (info?.bundleId ?? "") : bundleId,
                        version: version.isEmpty ? (info?.version ?? "") : version,
                        build: build.isEmpty ? (info?.build ?? "") : build
                    )
                } else {
                    guard let cert = certStore.certificates.first(where: { $0.id == selectedCertId }) ?? certStore.defaultCertificate else {
                        throw SigningError.validationFailed("请先选择签名证书")
                    }
                    output = try await SigningService.shared.signLocal(
                        ipaURL: ipaURL,
                        certificate: cert,
                        bundleId: bundleId.isEmpty ? nil : bundleId,
                        displayName: displayName.isEmpty ? nil : displayName,
                        version: version.isEmpty ? nil : version,
                        build: build.isEmpty ? nil : build
                    )
                }
                signResultURL = output
                history.add(SignRecord(
                    id: UUID().uuidString,
                    ipaName: ipaURL.lastPathComponent,
                    outputPath: output.path,
                    certificateName: certName,
                    date: Date(),
                    success: true,
                    message: "签名成功"
                ))
                appState.showToast("签名成功")
            } catch {
                let message = error.localizedDescription
                signError = message
                history.add(SignRecord(
                    id: UUID().uuidString,
                    ipaName: ipaURL.lastPathComponent,
                    outputPath: "",
                    certificateName: certName,
                    date: Date(),
                    success: false,
                    message: message
                ))
                appState.showToast("签名失败", error: true)
            }
        }
    }

    private func loadRemote() {
        guard !remoteLoaded else { return }
        let defaults = UserDefaults.standard
        var config = RemoteSignConfig.empty
        config.baseUrl = defaults.string(forKey: "xy.remoteSign.baseUrl") ?? ""
        config.timeout = defaults.object(forKey: "xy.remoteSign.timeout") as? Double ?? 120
        config.enabled = defaults.bool(forKey: "xy.remoteSign.enabled")
        config.apiKey = Keychain.get("xy.remoteSign.apiKey") ?? ""
        remote = config
        remoteLoaded = true
    }

    private func saveRemote() {
        let defaults = UserDefaults.standard
        defaults.set(remote.baseUrl, forKey: "xy.remoteSign.baseUrl")
        defaults.set(remote.timeout, forKey: "xy.remoteSign.timeout")
        defaults.set(remote.enabled, forKey: "xy.remoteSign.enabled")
        Keychain.set(remote.apiKey, for: "xy.remoteSign.apiKey")
    }
}

// MARK: - 导入证书

@MainActor
struct CertificateImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState

    @State private var p12URL: URL?
    @State private var profileURL: URL?
    @State private var password = ""
    @State private var showP12Picker = false
    @State private var showProfilePicker = false
    @State private var importing = false
    @State private var errorMessage: String?

    private let p12Type: UTType = UTType(filenameExtension: "p12") ?? .data
    private let profileType: UTType = UTType(filenameExtension: "mobileprovision") ?? .data

    var body: some View {
        NavigationStack {
            Form {
                Section("证书文件") {
                    Button {
                        showP12Picker = true
                    } label: {
                        fileRow(title: ".p12 证书", value: p12URL?.lastPathComponent)
                    }
                    .buttonStyle(.plain)
                    SecureField("p12 密码", text: $password)
                    Button {
                        showProfilePicker = true
                    } label: {
                        fileRow(title: ".mobileprovision 描述文件", value: profileURL?.lastPathComponent)
                    }
                    .buttonStyle(.plain)
                }
                Section {
                    Text("证书与描述文件仅保存在本机 Application Support（启用文件保护），密码保存在 Keychain。导入时会校验证书与描述文件的 Team ID 是否一致。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    if let errorMessage = errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundColor(.red)
                    }
                }
                Section {
                    Button {
                        importCertificate()
                    } label: {
                        HStack(spacing: 8) {
                            Spacer()
                            if importing { ProgressView() }
                            Text(importing ? "正在导入…" : "导入证书")
                                .font(.headline)
                            Spacer()
                        }
                        .padding(.vertical, 6)
                    }
                    .disabled(importing || p12URL == nil || profileURL == nil)
                }
            }
            .navigationTitle("导入证书")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .fileImporter(isPresented: $showP12Picker, allowedContentTypes: [p12Type]) { result in
                switch result {
                case .success(let url):
                    p12URL = url
                    errorMessage = nil
                case .failure(let error):
                    errorMessage = "选择 .p12 失败：\(error.localizedDescription)"
                }
            }
            .fileImporter(isPresented: $showProfilePicker, allowedContentTypes: [profileType]) { result in
                switch result {
                case .success(let url):
                    profileURL = url
                    errorMessage = nil
                case .failure(let error):
                    errorMessage = "选择描述文件失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func fileRow(title: String, value: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "doc.badge.plus")
                .foregroundColor(.brand)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundColor(.primary)
                Text(value ?? "点击选择文件")
                    .font(.caption)
                    .foregroundColor(value == nil ? .secondary : .brand)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    private func importCertificate() {
        guard let p12URL = p12URL, let profileURL = profileURL, !importing else { return }
        errorMessage = nil
        importing = true
        do {
            try CertificateStore.shared.importCertificate(p12URL: p12URL, password: password, profileURL: profileURL)
            importing = false
            appState.showToast("证书导入成功")
            dismiss()
        } catch {
            importing = false
            errorMessage = error.localizedDescription
        }
    }
}
