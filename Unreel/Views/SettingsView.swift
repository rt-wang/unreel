import SwiftUI

/// Settings sheet from the home screen: your apps (add with +, swipe to
/// remove), each app's filters, and sign out.
struct SettingsView: View {
    var initialPlatform: Platform?
    private let platforms = RuleBook.shared.platforms

    @Environment(SessionStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Platform] = []
    @State private var confirmSignOut = false

    private var shown: [Platform] { settings.shownPlatforms(from: platforms) }
    private var addable: [Platform] { platforms.filter { !settings.isShown($0) } }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    ForEach(shown) { platform in
                        NavigationLink(value: platform) {
                            HStack(spacing: 14) {
                                PlatformIcon(platform: platform, size: 34)
                                Text(platform.name)
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            // Keep at least one app on the home screen.
                            if shown.count > 1 {
                                Button("Remove", role: .destructive) {
                                    withAnimation { settings.setShown(false, platform) }
                                }
                                .tint(.red)
                            }
                        }
                    }
                } header: {
                    EyebrowHeader(title: "Your apps")
                } footer: {
                    Text("Tap an app for its filters. Swipe left to take it off the home screen.")
                }
                .listRowBackground(Theme.surface)

                Section {
                    Button("Sign out of all sites", role: .destructive) { confirmSignOut = true }
                        .listRowBackground(Theme.surface)
                } footer: {
                    Text("Clears cookies and site data for every site in Unreel.")
                }
            }
            .themedList()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Platform.self) { PlatformFiltersView(platform: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(Array(addable.enumerated()), id: \.element.id) { index, platform in
                            if index > 0 { Divider() }
                            Button(platform.name) {
                                withAnimation { settings.setShown(true, platform) }
                            }
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .disabled(addable.isEmpty)
                    .accessibilityLabel("Add app")
                }
            }
            .confirmationDialog("Sign out of every site?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) {
                    Task { await store.clearWebsiteData() }
                }
            }
        }
        .tint(Theme.green)
        .environment(\.closeSettings, { dismiss() })
        .onAppear {
            if let initialPlatform, path.isEmpty { path = [initialPlatform] }
        }
    }
}

/// All filters for one platform, grouped into sections.
struct PlatformFiltersView: View {
    let platform: Platform
    @Environment(AppSettings.self) private var settings

    var body: some View {
        List {
            ForEach(platform.sections) { section in
                Section {
                    ForEach(section.features) { feature in
                        FeatureRow(feature: feature, platform: platform)
                    }
                    .listRowBackground(Theme.surface)
                } header: {
                    EyebrowHeader(title: section.title)
                }
            }

            Section {
                NavigationLink {
                    CustomRulesView(platform: platform)
                } label: {
                    LabeledContent {
                        let count = settings.customRuleCount(in: platform)
                        Text(count == 0 ? "None" : "\(count)")
                    } label: {
                        Text("Custom rules")
                    }
                }
                .listRowBackground(Theme.surface)
            } header: {
                EyebrowHeader(title: "Advanced")
            } footer: {
                Text("Changes apply the next time you open \(platform.name).")
            }
        }
        .themedList()
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 10) {
                PlatformIcon(platform: platform, size: 52)
                Text(platform.name).font(Theme.serif(22))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Theme.background)
        }
        .navigationTitle(platform.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Opened straight from a long press there's no list to go back
            // to, so give it its own way out.
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { closeSheet() }
            }
        }
    }

    @Environment(\.closeSettings) private var closeSheet
}

private struct CloseSettingsKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

extension EnvironmentValues {
    /// Dismisses the whole settings sheet from a pushed page.
    var closeSettings: () -> Void {
        get { self[CloseSettingsKey.self] }
        set { self[CloseSettingsKey.self] = newValue }
    }
}

private struct FeatureRow: View {
    let feature: Feature
    let platform: Platform
    @Environment(AppSettings.self) private var settings

    private var parentIsActive: Bool {
        guard let parentID = feature.parent,
              let parent = platform.features.first(where: { $0.id == parentID }) else { return true }
        return settings.isActive(parent, in: platform)
    }

    var body: some View {
        Toggle(isOn: Binding(
            get: { settings.isEnabled(feature, in: platform) },
            set: { settings.setEnabled($0, feature, in: platform) }
        )) {
            VStack(alignment: .leading, spacing: 3) {
                Text(feature.title)
                    .font(Theme.grotesk(16))
                Text(feature.detail)
                    .font(Theme.grotesk(12))
                    .foregroundStyle(Theme.muted)
            }
            .padding(.vertical, 2)
        }
        .padding(.leading, feature.parent == nil ? 0 : 24)
        .disabled(!parentIsActive)
        .opacity(parentIsActive ? 1 : 0.45)
    }
}

/// Free-form rules for when the built-in filters miss something.
private struct CustomRulesView: View {
    let platform: Platform
    @Environment(AppSettings.self) private var settings
    @State private var hide = ""
    @State private var block = ""

    private var invalidBlockLines: [String] {
        block.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("//") && ActiveRules.regex($0) == nil }
    }

    var body: some View {
        Form {
            Section {
                editor($hide, placeholder: "article:has(video)\nhtml[data-unreel-path='/explore/'] main")
            } header: {
                Text("Hide elements")
            } footer: {
                Text("CSS selectors, one per line. Matching elements are hidden. `html[data-unreel-path='/']` limits a rule to one page.")
            }

            Section {
                editor($block, placeholder: "^/explore/\n^/stories/")
                ForEach(invalidBlockLines, id: \.self) { line in
                    Label("Not a valid pattern: \(line)", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            } header: {
                Text("Block pages")
            } footer: {
                Text("Regular expressions, one per line, matched against the URL path and query (for example `/explore/`). Matching pages never open.")
            }
        }
        .listRowBackground(Theme.surface)
        .themedList()
        .navigationTitle("Custom rules")
        .onAppear {
            hide = settings.customText(.hide, in: platform)
            block = settings.customText(.block, in: platform)
        }
        .onDisappear {
            settings.setCustomText(hide, .hide, in: platform)
            settings.setCustomText(block, .block, in: platform)
        }
    }

    private func editor(_ text: Binding<String>, placeholder: String) -> some View {
        TextEditor(text: text)
            .font(.system(.footnote, design: .monospaced))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .frame(minHeight: 120)
            .overlay(alignment: .topLeading) {
                if text.wrappedValue.isEmpty {
                    Text(placeholder)
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 8)
                        .padding(.leading, 5)
                        .allowsHitTesting(false)
                }
            }
    }
}
