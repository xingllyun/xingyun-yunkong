import SwiftUI
import UIKit
import WebKit
import SafariServices
import UniformTypeIdentifiers

// MARK: - 应用图标

@MainActor
struct AppIconView: View {
    @EnvironmentObject private var appState: AppState
    let bundleId: String
    var iconUrl: String = ""
    var size: CGFloat = 48

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                .fill(Color.brand.opacity(0.12))
            if let image = localImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if let remote = remoteURL {
                AsyncImage(url: remote) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
    }

    private var localImage: UIImage? {
        guard let path = appState.localApps[bundleId]?.iconPath, !path.isEmpty else { return nil }
        return UIImage(contentsOfFile: path)
    }

    private var remoteURL: URL? {
        guard !iconUrl.isEmpty else { return nil }
        return absoluteURL(iconUrl)
    }

    private var placeholder: some View {
        Text(String(bundleId.prefix(1)).uppercased())
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundColor(.brand)
    }
}

// MARK: - 通用小部件

@MainActor
struct StatusBadge: View {
    let text: String
    var color: Color = .brand

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundColor(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.14))
            .clipShape(Capsule())
    }
}

@MainActor
struct InfoBanner: View {
    let text: String
    var icon: String = "info.circle.fill"

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .foregroundColor(.brand)
                .font(.footnote)
            Text(text)
                .font(.footnote)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.brand.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

@MainActor
struct CopyRow: View {
    @EnvironmentObject private var appState: AppState
    let title: String
    let value: String

    var body: some View {
        Button {
            UIPasteboard.general.string = value
            appState.showToast("已复制\(title)")
        } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(value)
                        .font(.subheadline)
                        .foregroundColor(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                Image(systemName: "doc.on.doc")
                    .font(.footnote)
                    .foregroundColor(.brand)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

@MainActor
struct EmptyHintView: View {
    let icon: String
    let title: String
    var message: String = ""

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 36))
                .foregroundColor(.secondary.opacity(0.7))
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundColor(.secondary)
            if !message.isEmpty {
                Text(message)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .padding(.horizontal, 24)
    }
}

// MARK: - 工具函数

/// 把相对路径或完整地址转成绝对 URL（上传图片等）
func absoluteURL(_ string: String) -> URL? {
    let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty { return nil }
    if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
        return URL(string: trimmed)
    }
    let base = APIClient.shared.serverURL
    if trimmed.hasPrefix("/") {
        return URL(string: base + trimmed)
    }
    return URL(string: base + "/" + trimmed)
}

func xyIsValidURL(_ string: String) -> Bool {
    let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: trimmed),
          let scheme = url.scheme?.lowercased(),
          scheme == "http" || scheme == "https",
          let host = url.host, !host.isEmpty else {
        return false
    }
    return true
}

func xyErrorText(_ error: Error) -> String {
    if let apiError = error as? APIError {
        return apiError.message
    }
    return error.localizedDescription
}

// MARK: - Safari

struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.preferredControlTintColor = UIColor(Color.brand)
        return controller
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

// MARK: - HTML 渲染（禁用 JavaScript，链接用系统浏览器打开）

struct HTMLContentView: UIViewRepresentable {
    let html: String
    var baseURL: URL? = nil

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        guard context.coordinator.lastHTML != html else { return }
        context.coordinator.lastHTML = html
        webView.loadHTMLString(Self.document(html: html), baseURL: baseURL)
    }

    static func document(html: String) -> String {
        """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <style>
        :root { color-scheme: light dark; }
        body {
            margin: 0; padding: 16px 16px 32px;
            font-family: -apple-system, "PingFang SC", "Helvetica Neue", sans-serif;
            font-size: 16px; line-height: 1.7; color: #1c1c1e; background: transparent;
            word-wrap: break-word; -webkit-text-size-adjust: 100%;
        }
        h1 { font-size: 22px; margin: 0.6em 0 0.4em; }
        h2 { font-size: 19px; margin: 0.8em 0 0.4em; }
        h3 { font-size: 17px; margin: 0.8em 0 0.4em; }
        p { margin: 0.6em 0; }
        img { max-width: 100%; height: auto; border-radius: 8px; }
        a { color: #008577; text-decoration: none; }
        pre { background: rgba(127,127,127,0.12); padding: 12px; border-radius: 8px; overflow-x: auto; font-size: 13px; line-height: 1.5; }
        code { font-family: ui-monospace, Menlo, monospace; font-size: 0.92em; }
        blockquote { margin: 0.6em 0; padding-left: 12px; border-left: 3px solid #008577; color: #6b6b70; }
        table { border-collapse: collapse; width: 100%; font-size: 14px; }
        th, td { border: 1px solid rgba(127,127,127,0.35); padding: 6px 8px; text-align: left; }
        hr { border: none; border-top: 1px solid rgba(127,127,127,0.3); margin: 1em 0; }
        @media (prefers-color-scheme: dark) {
            body { color: #e5e5e7; }
            a { color: #4dd0c4; }
            blockquote { color: #a1a1a6; }
            blockquote { border-left-color: #4dd0c4; }
        }
        </style>
        </head>
        <body>\(html)</body>
        </html>
        """
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var lastHTML: String?

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            let scheme = url.scheme?.lowercased() ?? ""
            if ["http", "https", "mailto", "tel"].contains(scheme) {
                UIApplication.shared.open(url)
            }
            decisionHandler(.cancel)
        }
    }
}

// MARK: - JSON 文件导出

struct JSONDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
