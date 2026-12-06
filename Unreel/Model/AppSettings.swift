import Foundation
import Observation

/// Which features are on, plus your own extra rules, stored per platform in
/// UserDefaults.
@Observable
final class AppSettings {
    private let defaults: UserDefaults
    /// Bumped on every change so web sessions know to rebuild with new rules.
    private(set) var revision = 0
    /// Bumped when apps are shown or hidden. Kept apart from `revision` so
    /// that doesn't reload open sites.
    private(set) var appsRevision = 0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    // MARK: Apps on the home screen

    func isShown(_ platform: Platform) -> Bool {
        _ = appsRevision
        return defaults.object(forKey: "app.\(platform.id).shown") as? Bool ?? platform.shownByDefault ?? true
    }

    func setShown(_ shown: Bool, _ platform: Platform) {
        defaults.set(shown, forKey: "app.\(platform.id).shown")
        appsRevision += 1
    }

    func shownPlatforms(from all: [Platform] = RuleBook.shared.platforms) -> [Platform] {
        all.filter(isShown)
    }

    // MARK: Built-in features

    func isEnabled(_ feature: Feature, in platform: Platform) -> Bool {
        _ = revision // register observation
        return defaults.object(forKey: "feature.\(platform.id).\(feature.id)") as? Bool ?? feature.enabledByDefault
    }

    func setEnabled(_ enabled: Bool, _ feature: Feature, in platform: Platform) {
        defaults.set(enabled, forKey: "feature.\(platform.id).\(feature.id)")
        revision += 1
    }

    /// On, and its parent (if any) is on too.
    func isActive(_ feature: Feature, in platform: Platform) -> Bool {
        guard isEnabled(feature, in: platform) else { return false }
        guard let parentID = feature.parent else { return true }
        guard let parent = platform.features.first(where: { $0.id == parentID }) else { return false }
        return isActive(parent, in: platform)
    }

    // MARK: Custom rules

    enum CustomKind: String {
        case hide, block
    }

    func customText(_ kind: CustomKind, in platform: Platform) -> String {
        _ = revision
        return defaults.string(forKey: "custom.\(platform.id).\(kind.rawValue)") ?? ""
    }

    func setCustomText(_ text: String, _ kind: CustomKind, in platform: Platform) {
        defaults.set(text, forKey: "custom.\(platform.id).\(kind.rawValue)")
        revision += 1
    }

    /// Non-empty, non-comment lines.
    func customLines(_ kind: CustomKind, in platform: Platform) -> [String] {
        customText(kind, in: platform)
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("//") }
    }

    func customRuleCount(in platform: Platform) -> Int {
        customLines(.hide, in: platform).count + customLines(.block, in: platform).count
    }
}
