import SwiftUI

/// The first screen: the apps side by side in the middle of an otherwise
/// empty page. Tap to open, hold for filters.
struct HomeView: View {
    let platforms: [Platform]
    /// False while a site is open on top. Turning true replays the pop-in.
    let isVisible: Bool
    var onOpen: (Platform) -> Void

    @State private var showSettings = false
    @State private var filtersFor: Platform?
    @State private var popped = false

    var body: some View {
        ZStack {
            PaperBackground()

            VStack(spacing: 0) {
                topBar

                Spacer()

                // Up to three in a row; four make a square.
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(84), spacing: 40), count: columns), spacing: 34) {
                    ForEach(Array(platforms.enumerated()), id: \.element.id) { index, platform in
                        AppTile(platform: platform, onOpen: { onOpen(platform) }, onFilters: { filtersFor = platform })
                            .scaleEffect(popped ? 1 : 0.3)
                            .opacity(popped ? 1 : 0)
                            .animation(
                                .spring(response: 0.5, dampingFraction: 0.6).delay(0.15 + Double(index) * 0.09),
                                value: popped
                            )
                    }
                }
                .fixedSize()

                if platforms.isEmpty {
                    Button("Choose apps in Settings") { showSettings = true }
                        .font(Theme.grotesk(15))
                        .foregroundStyle(Theme.ink.opacity(0.6))
                }

                Spacer()

                Text("Hold an icon for its filters")
                    .font(Theme.grotesk(12))
                    .foregroundStyle(Theme.ink.opacity(0.3))
                    .padding(.bottom, 8)
                    .opacity(popped ? 1 : 0)
                    .animation(.easeOut(duration: 0.4).delay(0.5), value: popped)
            }
            .padding(.horizontal, 22)
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(item: $filtersFor) { SettingsView(initialPlatform: $0) }
        .onAppear { popped = true }
        .onChange(of: isVisible) { _, visible in
            guard visible else { return }
            popped = false
            Task {
                try? await Task.sleep(for: .milliseconds(120))
                popped = true
            }
        }
        #if DEBUG
        // `-filters instagram` opens that platform's filters on launch.
        .onAppear {
            let id = UserDefaults.standard.string(forKey: "filters")
            filtersFor = RuleBook.shared.platforms.first { $0.id == id }
            if UserDefaults.standard.bool(forKey: "settings") { showSettings = true }
        }
        #endif
    }

    private var columns: Int {
        platforms.count == 4 ? 2 : max(1, min(platforms.count, 3))
    }

    private var topBar: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Unreel")
                .wordmark()
            Spacer()
            Button("Settings") { showSettings = true }
                .font(Theme.grotesk(15))
        }
        .foregroundStyle(Theme.ink)
        .padding(.top, 10)
    }
}

private struct AppTile: View {
    let platform: Platform
    let onOpen: () -> Void
    let onFilters: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(spacing: 10) {
                PlatformIcon(platform: platform, size: 76)
                Text(platform.name)
                    .font(Theme.grotesk(13))
                    .foregroundStyle(Theme.ink.opacity(0.8))
            }
        }
        .buttonStyle(PressableStyle())
        .contextMenu {
            Button("Open \(platform.name)", systemImage: "arrow.up.forward.app", action: onOpen)
            Button("Filters", systemImage: "slider.horizontal.3", action: onFilters)
        } preview: {
            PlatformIcon(platform: platform, size: 160)
        }
        .accessibilityHint("Hold for filters")
    }
}

private struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}
