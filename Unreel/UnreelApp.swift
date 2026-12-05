import SwiftUI

@main
struct UnreelApp: App {
    @State private var settings: AppSettings
    @State private var store: SessionStore

    init() {
        #if DEBUG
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
        #if DEBUG
        // `-open youtube` as a launch argument jumps straight into a site.
        .onAppear {
            let id = UserDefaults.standard.string(forKey: "open")
            open = RuleBook.shared.platforms.first { $0.id == id }
        }
        #endif
    }
}
