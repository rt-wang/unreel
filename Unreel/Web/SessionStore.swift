import Foundation
import Observation
import WebKit

/// Owns one WebSession per platform and rebuilds them when settings change.
@MainActor
@Observable
final class SessionStore {
    // Not observed: these are filled lazily while SwiftUI renders.
    @ObservationIgnored private var sessions: [String: WebSession] = [:]
    @ObservationIgnored private var builtAtRevision: [String: Int] = [:]
    private let settings: AppSettings

    init(settings: AppSettings) {
        self.settings = settings
    }

    func session(for platform: Platform) -> WebSession {
        if let existing = sessions[platform.id], builtAtRevision[platform.id] == settings.revision {
            return existing
        }
        let rules = ActiveRules(platform: platform, settings: settings)
        let session = WebSession(platform: platform, rules: rules)
        sessions[platform.id] = session
        builtAtRevision[platform.id] = settings.revision
        return session
    }

    /// Builds the sessions for the apps on the home screen ahead of a tap,
    /// so WebKit's processes are running and each site has loaded (off
    /// screen) by the time it opens. One at a time, the last one you opened
    /// first: loading them all at once makes each one slower.
    func prewarm(_ platforms: [Platform]) async {
        let last = UserDefaults.standard.string(forKey: Self.lastOpenedKey)
        let ordered = platforms.filter { $0.id == last } + platforms.filter { $0.id != last }
        for platform in ordered {
            if Task.isCancelled { return }
            if sessions[platform.id] != nil, builtAtRevision[platform.id] == settings.revision { continue }
            let session = session(for: platform)
            // Wait for it to show something (or give up after 10 s).
            for _ in 0..<100 where !session.hasLoaded && session.loadError == nil {
                if Task.isCancelled { return }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    static let lastOpenedKey = "lastOpened"

    /// Signs out of everything by wiping cookies and site storage.
    func clearWebsiteData() async {
        let store = WKWebsiteDataStore.default()
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        sessions.removeAll()
        builtAtRevision.removeAll()
    }
}
