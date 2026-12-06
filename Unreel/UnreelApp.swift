import SwiftUI

@main
struct UnreelApp: App {
    @State private var settings: AppSettings
    @State private var store: SessionStore

    init() {
        #if DEBUG
        Timing.mark("app init")
        // UNREEL_DEFAULTS='{"feature.tiktok.inboxOnly":true}' in the launch
        // environment overrides settings for one launch without saving them.
        // (devicectl swallows some `-key value` launch arguments.)
        if let json = ProcessInfo.processInfo.environment["UNREEL_DEFAULTS"]?.data(using: .utf8),
           let values = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] {
            var domain = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
            domain.merge(values) { $1 }
            UserDefaults.standard.setVolatileDomain(domain, forName: UserDefaults.argumentDomain)
        }
        // `-resetDefaults` starts from a clean slate (used by the UI tests).
        if ProcessInfo.processInfo.arguments.contains("-resetDefaults"),
           let id = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: id)
        }
        #endif
        let settings = AppSettings()
        _settings = State(initialValue: settings)
        _store = State(initialValue: SessionStore(settings: settings))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(store)
        }
    }
}

struct RootView: View {
    @Environment(SessionStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @State private var open: Platform?

    var body: some View {
        ZStack {
            HomeView(platforms: settings.shownPlatforms(), isVisible: open == nil) { platform in
                withAnimation(.spring(duration: 0.4)) { open = platform }
            }

            if let platform = open {
                BrowserScreen(session: store.session(for: platform)) {
                    withAnimation(.spring(duration: 0.4)) { open = nil }
                } onSwitch: { other in
                    withAnimation(.spring(duration: 0.4)) { open = other }
                }
                .id(platform.id)
                // Zooms up like an app launching from the home screen.
                .transition(.asymmetric(
                    insertion: .scale(scale: 0.6).combined(with: .opacity),
                    removal: .scale(scale: 0.9).combined(with: .opacity)
                ))
                .zIndex(1)
            }
        }
        // Load the sites in the background while the home screen is up, so
        // tapping one opens it straight away. Again after filters change,
        // since that rebuilds the session.
        .onChange(of: open) { _, platform in
            if let platform { UserDefaults.standard.set(platform.id, forKey: SessionStore.lastOpenedKey) }
        }
        .task(id: "\(settings.revision)-\(settings.appsRevision)") {
            // Let the home screen's pop-in animation finish first.
            try? await Task.sleep(for: .milliseconds(600))
            await store.prewarm(settings.shownPlatforms())
        }
        #if DEBUG
        // `-open youtube` as a launch argument jumps straight into a site.
        .onAppear {
            let id = UserDefaults.standard.string(forKey: "open")
            Timing.mark("home appear")
            if let platform = RuleBook.shared.platforms.first(where: { $0.id == id }) {
                // `openAfter` (seconds) waits on the home screen first, like a person would.
                let delay = UserDefaults.standard.double(forKey: "openAfter")
                Task {
                    try? await Task.sleep(for: .seconds(delay))
                    Timing.tap = CFAbsoluteTimeGetCurrent()
                    Timing.mark("tap \(platform.id)")
                    open = platform
                }
            }
        }
        #endif
    }
}
