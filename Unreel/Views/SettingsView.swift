import SwiftUI

/// Settings sheet from the home screen: one row per platform, plus sign out.
struct SettingsView: View {
    let platforms: [Platform]
    var initialPlatform: Platform?

    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Platform] = []
    @State private var confirmSignOut = false

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    ForEach(platforms) { platform in
                        NavigationLink(value: platform) {
                            HStack(spacing: 14) {
                                PlatformIcon(platform: platform, size: 34)
                                Text(platform.name)
                            }
                        }
                    }
                } header: {
                    EyebrowHeader(title: "Filters")
                }
                .listRowBackground(Theme.surface)

                Section {
                    Button("Sign out of all sites", role: .destructive) { confirmSignOut = true }
                        .listRowBackground(Theme.surface)
                } footer: {
                    Text("Clears cookies and site data for Instagram, YouTube and Google.")
                }
            }
            .themedList()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Platform.self) { PlatformFiltersView(platform: $0) }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .confirmationDialog("Sign out of Instagram, YouTube and Google?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) {
                    Task { await store.clearWebsiteData() }
                }
            }
        }
        .tint(Theme.green)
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
