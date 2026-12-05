import Foundation

/// The rules of one platform's active features (plus your custom rules),
/// compiled for both the native side (full page loads) and the injected
/// script (in-page navigation and element hiding).
struct ActiveRules {
    let platform: Platform
    let homeURL: URL
    let desktopSite: Bool
    private let homePath: String
    private let blockPaths: [String]
    private let hideSelectors: [String]
    private let hideIfText: [TextRule]
    private let redirects: [Redirect]
    private let exceptions: [Exception]
    private let css: String

    private let blockRegexes: [NSRegularExpression]
    private let redirectRegexes: [(NSRegularExpression, String)]
    private let exceptionRegexes: [(path: NSRegularExpression, from: NSRegularExpression)]

    init(platform: Platform, settings: AppSettings) {
        let active = platform.features.filter { settings.isActive($0, in: platform) }
        self.platform = platform
        homePath = active.compactMap(\.homePath).last ?? platform.homePath
        desktopSite = active.contains { $0.desktopSite == true }
        homeURL = URL(string: homePath, relativeTo: platform.startURL)?.absoluteURL ?? platform.startURL

        let customBlock = settings.customLines(.block, in: platform).filter { Self.regex($0) != nil }
        blockPaths = active.flatMap { $0.blockPaths ?? [] } + customBlock
        hideSelectors = active.flatMap { $0.hideSelectors ?? [] } + settings.customLines(.hide, in: platform)
        hideIfText = active.flatMap { $0.hideIfText ?? [] }
        redirects = active.flatMap { $0.redirects ?? [] }
        exceptions = active.flatMap { $0.exceptions ?? [] }
        css = ([platform.cleanupCSS] + active.compactMap(\.css)).joined(separator: "\n")

        blockRegexes = blockPaths.compactMap(Self.regex)
        redirectRegexes = redirects.compactMap { r in Self.regex(r.from).map { ($0, r.to) } }
        exceptionRegexes = exceptions.compactMap { e in
            guard let path = Self.regex(e.path), let from = Self.regex(e.from) else { return nil }
            return (path, from)
        }
    }

    static func regex(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern)
    }

    /// Path plus query, which is what every rule is matched against.
    static func target(of url: URL) -> String {
        let path = url.path.isEmpty ? "/" : url.path
        return url.query.map { "\(path)?\($0)" } ?? path
    }

    /// Whether navigating from `current` to `url` should be stopped.
    func isBlocked(_ url: URL, from current: URL?) -> Bool {
        let target = Self.target(of: url)
        guard blockRegexes.contains(where: { $0.matches(target) }) else { return false }
        if let current {
            let source = Self.target(of: current)
            if exceptionRegexes.contains(where: { $0.path.matches(target) && $0.from.matches(source) }) {
                return false
            }
        }
        return true
    }

    func redirect(for url: URL) -> URL? {
        let path = url.path
        let range = NSRange(path.startIndex..., in: path)
        for (regex, template) in redirectRegexes where regex.matches(path) {
            let rewritten = regex.stringByReplacingMatches(in: path, range: range, withTemplate: template)
            return URL(string: rewritten, relativeTo: url)?.absoluteURL
        }
        return nil
    }

    /// JavaScript that defines the config object and then runs Blocker.js.
    var userScriptSource: String {
        var config: [String: Any] = [
            "blockPaths": blockPaths,
            "hideSelectors": hideSelectors,
            "hideIfText": hideIfText.map { ["selector": $0.selector, "within": $0.within, "text": $0.text] },
            "redirects": redirects.map { ["from": $0.from, "to": $0.to] },
            "exceptions": exceptions.map { ["path": $0.path, "from": $0.from] },
            "cleanupCSS": css,
            "flags": (platform.flags ?? []).map { ["name": $0.name, "selector": $0.selector, "text": $0.text] },
            "homePath": homePath,
            "wideViewport": platform.wideViewport.map { ["path": $0.path, "width": $0.width] as Any } ?? NSNull(),
        ]
        #if DEBUG
        config["debug"] = true
        #endif
        let json = (try? JSONSerialization.data(withJSONObject: config))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return "window.__UNREEL_CONFIG__ = \(json);\n" + Self.blockerScript
    }

    private static let blockerScript: String = {
        guard let url = Bundle.main.url(forResource: "Blocker", withExtension: "js"),
              let source = try? String(contentsOf: url, encoding: .utf8) else {
            fatalError("Blocker.js is missing from the app bundle")
        }
        return source
    }()
}

private extension NSRegularExpression {
    func matches(_ string: String) -> Bool {
        firstMatch(in: string, range: NSRange(string.startIndex..., in: string)) != nil
    }
}
