import SwiftUI

/// Full-screen site with no browser chrome: the page, a hairline loading
/// bar, a "blocked" note, and a small eye button for getting out.
///
/// Leaving a site:
/// - tap the eye button to go back to the picker,
/// - hold it to jump straight to another app,
/// - or swipe in from the left edge when there's no page to go back to.
struct BrowserScreen: View {
    @ObservedObject var session: WebSession
    var onClose: () -> Void
    var onSwitch: (Platform) -> Void

    @Environment(AppSettings.self) private var settings
    @AppStorage("switchHintShown") private var hintShownCount = 0
    @State private var showHint = false
    @GestureState private var edgeDrag: CGFloat = 0

    private var otherPlatforms: [Platform] {
        settings.shownPlatforms().filter { $0 != session.platform }
    }

    var body: some View {
        WebView(session: session)
            .background(edges.ignoresSafeArea())
            .offset(x: edgeDrag * 0.5)
            .overlay(alignment: .top) { progressBar }
            .overlay(alignment: .top) { toast }
            .animation(.spring(duration: 0.35), value: session.toast)
            .animation(.easeOut(duration: 0.2), value: session.isLoading)
            .overlay { if !session.hasLoaded { LoadingView(session: session) } }
            .animation(.easeOut(duration: 0.3), value: session.hasLoaded)
            .overlay(alignment: .leading) { edgeSwipeArea }
            .overlay {
                FloatingEyeButton(
                    platforms: otherPlatforms,
                    showHint: showHint,
                    onHome: onClose,
                    onSwitch: onSwitch,
                    onReload: { session.webView.reload() }
                )
            }
            .sheet(item: $session.externalURL) { item in
                SafariView(url: item.url).ignoresSafeArea()
            }
            .onChange(of: session.hasLoaded, initial: true) { _, loaded in
                #if DEBUG
                if loaded { Timing.mark("visible \(session.platform.id)") }
                #endif
                guard loaded, hintShownCount < 3 else { return }
                hintShownCount += 1
                Task {
                    try? await Task.sleep(for: .milliseconds(600))
                    withAnimation(.spring(duration: 0.4)) { showHint = true }
                    try? await Task.sleep(for: .seconds(4))
                    withAnimation(.easeOut(duration: 0.3)) { showHint = false }
                }
            }
    }

    /// Paints the status bar area in the colour at the top of the page and
    /// the home indicator area in the colour at its bottom (usually the
    /// site's tab bar), so the site looks edge to edge.
    private var edges: some View {
        let fallback = session.themeColor.map(Color.init(uiColor:)) ?? Theme.background
        return VStack(spacing: 0) {
            (session.topColor.map(Color.init(uiColor:)) ?? fallback)
            (session.bottomColor.map(Color.init(uiColor:)) ?? fallback)
        }
        .animation(.easeOut(duration: 0.2), value: session.topColor)
        .animation(.easeOut(duration: 0.2), value: session.bottomColor)
    }

    /// A thin strip on the left edge. When the site has no page to go back
    /// to, swiping in from it returns to the picker; otherwise WebKit's own
    /// back-swipe handles it.
    @ViewBuilder private var edgeSwipeArea: some View {
        if !session.canGoBack {
            Color.clear
                .frame(width: 18)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 10)
                        .updating($edgeDrag) { value, state, _ in
                            state = max(0, value.translation.width)
                        }
                        .onEnded { value in
                            if value.translation.width > 90 || value.predictedEndTranslation.width > 220 {
                                onClose()
                            }
                        }
                )
        }
    }

    @ViewBuilder private var progressBar: some View {
        if session.isLoading && session.hasLoaded {
            GeometryReader { geo in
                Rectangle()
                    .fill(Theme.ink.opacity(0.8))
                    .frame(width: max(24, geo.size.width * session.progress), height: 1.5)
                    .animation(.easeOut(duration: 0.25), value: session.progress)
            }
            .frame(height: 1.5)
            .transition(.opacity)
        }
    }

    @ViewBuilder private var toast: some View {
        if let message = session.toast {
            Text(message)
                .font(Theme.grotesk(13, medium: true))
                .foregroundStyle(Theme.background)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(Theme.ink, in: Capsule())
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

/// A small eye button you can drag to either edge. Tap: back to the
/// picker. Hold: jump to another app or reload.
struct FloatingEyeButton: View {
    let platforms: [Platform]
    let showHint: Bool
    let onHome: () -> Void
    let onSwitch: (Platform) -> Void
    let onReload: () -> Void

    @AppStorage("homeButton.right") private var onRight = true
    @AppStorage("homeButton.y") private var yFraction = 0.72
    @GestureState private var drag: CGSize = .zero

    private let size: CGFloat = 40
    private let margin: CGFloat = 12

    var body: some View {
        GeometryReader { geo in
            let minX = margin + size / 2
            let maxX = geo.size.width - margin - size / 2
            let minY = size
            let maxY = geo.size.height - size
            let x = onRight ? maxX : minX
            let y = minY + (maxY - minY) * yFraction

            button
                .position(x: x + drag.width, y: y + drag.height)
                .gesture(
                    DragGesture(minimumDistance: 6)
                        .updating($drag) { value, state, _ in state = value.translation }
                        .onEnded { value in
                            onRight = x + value.translation.width > geo.size.width / 2
                            let endY = y + value.translation.height
                            yFraction = min(max((endY - minY) / (maxY - minY), 0), 1)
                        }
                )
                .animation(.spring(duration: 0.3), value: onRight)
                .animation(.spring(duration: 0.3), value: yFraction)
                .sensoryFeedback(.impact(weight: .light), trigger: onRight)

            if showHint {
                hint
                    .fixedSize()
                    .position(x: onRight ? x - 128 : x + 128, y: y)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    .allowsHitTesting(false)
            }
        }
    }

    private var button: some View {
        Image(systemName: "eye.fill")
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(Theme.ink)
            .frame(width: size, height: size)
            .background(Theme.background.opacity(0.82), in: Circle())
            .overlay(Circle().strokeBorder(Theme.ink.opacity(0.25), lineWidth: 0.5))
            .opacity(drag == .zero && !showHint ? 0.7 : 1)
            .scaleEffect(drag == .zero ? 1 : 1.1)
            .contentShape(Circle())
            .onTapGesture(perform: onHome)
            .contextMenu {
                ForEach(platforms) { platform in
                    Button("Switch to \(platform.name)", systemImage: "arrow.left.arrow.right") { onSwitch(platform) }
                }
                Button("All apps", systemImage: "square.grid.2x2", action: onHome)
                Button("Reload", systemImage: "arrow.clockwise", action: onReload)
            }
            .accessibilityLabel("Switch apps")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("eyeButton")
    }

    private var hint: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Tap to switch apps")
                .font(Theme.grotesk(13, medium: true))
            Text("or swipe in from the left edge")
                .font(Theme.grotesk(12))
                .opacity(0.6)
        }
        .foregroundStyle(Theme.background)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(width: 200, alignment: .leading)
        .background(Theme.ink, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Covers the web view until the site has drawn something.
private struct LoadingView: View {
    @ObservedObject var session: WebSession
    @State private var pulse = false

    var body: some View {
        let platform = session.platform
        ZStack {
            PaperBackground()
            VStack(spacing: 22) {
                PlatformIcon(platform: platform, size: 76)
                    .scaleEffect(pulse ? 1.03 : 0.97)
                    .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: pulse)
                    .onAppear { pulse = true }
                if let error = session.loadError {
                    Text(error)
                        .font(Theme.grotesk(14))
                        .foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 48)
                    Button("Try again") { session.goHome() }
                        .font(Theme.grotesk(15, medium: true))
                        .foregroundStyle(Theme.ink)
                }
            }
        }
        .transition(.opacity)
    }
}
