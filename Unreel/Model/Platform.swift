import Foundation

/// The contents of `Rules.json`. Site-specific rules live there, not in code,
/// so a selector fix after a site redesign is a one-line JSON change.
struct RuleBook: Decodable {
    let platforms: [Platform]

    static let shared: RuleBook = {
        guard let url = Bundle.main.url(forResource: "Rules", withExtension: "json") else {
            fatalError("Rules.json is missing from the app bundle")
        }
        do {
            return try JSONDecoder().decode(RuleBook.self, from: Data(contentsOf: url))
        } catch {
            fatalError("Rules.json is invalid: \(error)")
        }
    }()
}

struct Platform: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let tagline: String
    let symbol: String
    let accent: [String]
    let startURL: URL
    let homePath: String
    let blockedMessage: String
    let inAppHosts: [String]
    let cleanupCSS: String
    let sections: [FeatureSection]

    var features: [Feature] { sections.flatMap(\.features) }

    /// Whether a URL belongs to this platform (or its login flow) and should
    /// stay inside the app instead of opening in a Safari sheet.
    func keepsInApp(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return true }
        return inAppHosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    static func == (lhs: Platform, rhs: Platform) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct FeatureSection: Decodable, Identifiable, Hashable {
    let title: String
    let symbol: String
    let features: [Feature]
    var id: String { title }
}

struct Feature: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let enabledByDefault: Bool
    /// A child option only applies while its parent is on.
    let parent: String?
    /// Regexes matched against the URL path plus query string.
    let blockPaths: [String]?
    let hideSelectors: [String]?
    let hideIfText: [TextRule]?
    let redirects: [Redirect]?
    let exceptions: [Exception]?
    /// Replaces the platform's start page while this feature is on.
    let homePath: String?
}

struct Redirect: Codable, Hashable {
    let from: String
    let to: String
}

/// Hide each `selector` element that has a `within` descendant whose own
/// text matches `text`. For things CSS can't target, like "Sponsored" labels.
struct TextRule: Codable, Hashable {
    let selector: String
    let within: String
    let text: String
}

/// Allow a blocked `path` when you navigate to it from a page matching `from`.
struct Exception: Codable, Hashable {
    let path: String
    let from: String
}
