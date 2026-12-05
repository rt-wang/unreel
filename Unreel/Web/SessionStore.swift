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

    /// Signs out of everything by wiping cookies and site storage.
    func clearWebsiteData() async {
        let store = WKWebsiteDataStore.default()
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        sessions.removeAll()
        builtAtRevision.removeAll()
    }
}
