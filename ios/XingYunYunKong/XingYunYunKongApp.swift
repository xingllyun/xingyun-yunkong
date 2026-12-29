import SwiftUI

@main
@MainActor
struct XingYunYunKongApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .tint(.brand)
                .preferredColorScheme(nil)
        }
    }
}

@MainActor
struct RootView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        Group {
            if appState.isLoggedIn {
                MainView()
            } else {
                LoginView()
            }
        }
        .task { await appState.bootstrap() }
        .overlay(alignment: .bottom) { ToastOverlay() }
    }
}

@MainActor
struct ToastOverlay: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        Group {
            if let toast = appState.toast {
                Text(toast.text)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(toast.isError ? Color.red.opacity(0.9) : Color.black.opacity(0.82))
                    .clipShape(Capsule())
                    .padding(.horizontal, 32)
                    .padding(.bottom, 28)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: appState.toast)
    }
}

enum Route: Hashable {
    case appConfig(String)
    case announcement(String)
    case upgrade(String)
    case stats
    case signing
    case manualMode(String)
    case account
    case support
    case changelogs
    case help
    case feedback
    case feedbackDetail(Int)
    case softwareManagement
    case about
}

@MainActor
struct MainView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var path: [Route] = []
    @State private var showSidebar = false

    var body: some View {
        if horizontalSizeClass == .regular {
            NavigationSplitView {
                SidebarContent { route in
                    path.append(route)
                }
                .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 340)
            } detail: {
                NavigationStack(path: $path) {
                    HomeView(path: $path, showSidebar: { showSidebar = true })
                        .navigationDestination(for: Route.self) { RouteDestination(route: $0, path: $path) }
                }
            }
        } else {
            NavigationStack(path: $path) {
                HomeView(path: $path, showSidebar: { showSidebar = true })
                    .navigationDestination(for: Route.self) { RouteDestination(route: $0, path: $path) }
            }
            .sheet(isPresented: $showSidebar) {
                NavigationStack {
                    SidebarContent { route in
                        showSidebar = false
                        path.append(route)
                    }
                    .navigationTitle("星云云控")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("关闭") { showSidebar = false }
                        }
                    }
                }
            }
        }
    }
}

@MainActor
struct RouteDestination: View {
    @EnvironmentObject private var appState: AppState
    let route: Route
    @Binding var path: [Route]

    var body: some View {
        switch route {
        case .appConfig(let bundleId):
            if appState.app(for: bundleId) != nil {
                AppConfigView(bundleId: bundleId, path: $path)
            } else {
                MissingAppView()
            }
        case .announcement(let bundleId):
            if appState.app(for: bundleId) != nil {
                AnnouncementConfigView(bundleId: bundleId)
            } else {
                MissingAppView()
            }
        case .upgrade(let bundleId):
            if appState.app(for: bundleId) != nil {
                UpgradeConfigView(bundleId: bundleId)
            } else {
                MissingAppView()
            }
        case .stats:
            AppStatsView(path: $path)
        case .signing:
            SigningView(path: $path)
        case .manualMode(let bundleId):
            ManualModeView(bundleId: bundleId, path: $path)
        case .account:
            AccountView()
        case .support:
            SupportView()
        case .changelogs:
            ChangelogView()
        case .help:
            HelpView()
        case .feedback:
            FeedbackView()
        case .feedbackDetail(let id):
            FeedbackDetailView(feedbackId: id)
        case .softwareManagement:
            SoftwareManagementView(path: $path)
        case .about:
            AboutView()
        }
    }
}

@MainActor
struct MissingAppView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "shippingbox")
                .font(.system(size: 42))
                .foregroundColor(.secondary)
            Text("应用不存在或已被删除")
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
