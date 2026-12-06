import Combine
import UIKit
import WebKit

/// One long-lived web view per platform. Kept alive while the app runs so
/// switching between Instagram and YouTube keeps your place in each.
@MainActor
final class WebSession: NSObject, ObservableObject {
    let platform: Platform
    let rules: ActiveRules
    let webView: WKWebView

    @Published private(set) var progress: Double = 0
    @Published private(set) var isLoading = false
    @Published private(set) var canGoBack = false
    @Published private(set) var themeColor: UIColor?
    /// The page's own colours at its top and bottom edges, read from the
    /// rendered pixels, for painting the status bar and home indicator areas.
    @Published private(set) var topColor: UIColor?
    @Published private(set) var bottomColor: UIColor?
    /// False until the first page has drawn, so the UI can show a loading
    /// screen instead of a blank web view.
    @Published private(set) var hasLoaded = false
    @Published private(set) var loadError: String?
    @Published var toast: String?
    @Published var externalURL: IdentifiableURL?

    private var observations: [NSKeyValueObservation] = []
    private var toastTask: Task<Void, Never>?
    private var triedLogin = false
    private var edgeTask: Task<Void, Never>?

    init(platform: Platform, rules: ActiveRules) {
        self.platform = platform
        self.rules = rules
        #if DEBUG
        Timing.mark("session init \(platform.id)")
        #endif

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default() // keeps you logged in
        config.allowsInlineMediaPlayback = true
        // Present as mobile Safari so sites serve their normal mobile pages
        // and Google sign-in doesn't refuse the embedded browser.
        config.applicationNameForUserAgent = "Version/26.0 Mobile/15E148 Safari/604.1"
        if rules.desktopSite {
            config.defaultWebpagePreferences.preferredContentMode = .desktop
        }
        config.userContentController.addUserScript(WKUserScript(
            source: rules.userScriptSource,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))

        #if DEBUG
        Timing.mark("config built")
        #endif
        // Screen-sized from the start: a session can load off screen before
        // it's shown, and a zero-width page would lay out wrong.
        webView = WKWebView(frame: Self.screenBounds, configuration: config)
        #if DEBUG
        Timing.mark("webview created")
        #endif
        if rules.desktopSite {
            webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
        }
        super.init()

        config.userContentController.add(WeakScriptHandler(self), name: "unreel")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        #if DEBUG
        webView.isInspectable = true // Safari > Develop > [device] to debug selectors
        #endif

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pullToRefresh(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh

        observations = [
            webView.observe(\.estimatedProgress, options: .new) { [weak self] wv, _ in
                MainActor.assumeIsolated { self?.progress = wv.estimatedProgress }
            },
            webView.observe(\.isLoading, options: .new) { [weak self] wv, _ in
                MainActor.assumeIsolated { self?.isLoading = wv.isLoading }
            },
            webView.observe(\.canGoBack, options: .new) { [weak self] wv, _ in
                MainActor.assumeIsolated { self?.canGoBack = wv.canGoBack }
            },
            webView.observe(\.themeColor, options: .new) { [weak self] wv, _ in
                MainActor.assumeIsolated { self?.themeColor = wv.themeColor }
            },
        ]

        // Re-read the edge colours about once a second while on screen.
        // Pixels, not CSS: pages often paint headers with images or
        // gradients that getComputedStyle can't see.
        edgeTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return } // session closed or rebuilt
                await self.sampleEdges()
            }
        }

        var start = rules.homeURL
        #if DEBUG
        // `-url https://...` as a launch argument overrides the start page.
        if let override = UserDefaults.standard.string(forKey: "url").flatMap(URL.init(string:)) {
            start = override
        }
        #endif
        webView.load(URLRequest(url: start))
        #if DEBUG
        Timing.mark("load \(start.absoluteString)")
        #endif
    }

    /// The first page redirected somewhere blocked (a signed-out inbox
    /// sends you to the feed). Try the login page once, then give up with a
    /// message instead of a spinner.
    private func recoverFromBlockedStart() {
        if !triedLogin, let login = platform.loginPath,
           let url = URL(string: login, relativeTo: platform.startURL) {
            triedLogin = true
            webView.load(URLRequest(url: url))
        } else {
            loadError = "\(platform.blockedMessage). Sign in or turn off a filter to open this page."
        }
    }

    /// Swaps the loading screen for the page.
    private func reveal() {
        guard !hasLoaded else { return }
        hasLoaded = true
        #if DEBUG
        Timing.mark("reveal \(platform.id)")
        #endif
        Task { await sampleEdges() }
    }

    private static var screenBounds: CGRect {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return scene?.screen.bounds ?? CGRect(x: 0, y: 0, width: 390, height: 844)
    }

    func goHome() {
        triedLogin = false
        loadError = nil
        webView.load(URLRequest(url: rules.homeURL))
    }

    @objc private func pullToRefresh(_ sender: UIRefreshControl) {
        webView.reload()
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            sender.endRefreshing()
        }
    }

    fileprivate func showBlocked() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        toast = platform.blockedMessage
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { toast = nil }
        }
    }

    private func openOutside(_ url: URL) {
        switch url.scheme?.lowercased() {
        case "http", "https":
            externalURL = IdentifiableURL(url: url)
        case "mailto", "tel", "sms":
            UIApplication.shared.open(url)
        default:
            // instagram://, youtube://, intent:// and friends would bounce you
            // into the real app, which defeats the point. Drop them.
            break
        }
    }
}

// MARK: - Navigation policy

extension WebSession: WKNavigationDelegate, WKUIDelegate {
    /// `.allow` but without handing the URL to a matching native app via
    /// universal links. WebKit uses this value internally; it keeps a
    /// youtube.com link from opening the YouTube app.
    private static let allowWithoutAppLinks = WKNavigationActionPolicy(
        rawValue: WKNavigationActionPolicy.allow.rawValue + 2
    ) ?? .allow

    func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = action.request.url else { return decisionHandler(.allow) }
        #if DEBUG
        if action.targetFrame?.isMainFrame ?? true { Timing.mark("policy \(url.absoluteString.prefix(80))") }
        #endif

        // Leave iframes (players, login widgets, ads) alone.
        if let frame = action.targetFrame, !frame.isMainFrame {
            return decisionHandler(.allow)
        }

        let scheme = url.scheme?.lowercased() ?? ""
        if ["about", "blob", "data"].contains(scheme) {
            return decisionHandler(.allow)
        }
        if scheme != "http" && scheme != "https" {
            decisionHandler(.cancel)
            openOutside(url)
            return
        }
        if !platform.keepsInApp(url) {
            decisionHandler(.cancel)
            openOutside(url)
            return
        }
        if let target = rules.redirect(for: url) {
            decisionHandler(.cancel)
            webView.load(URLRequest(url: target))
            return
        }
        if rules.isBlocked(url, from: webView.url) {
            #if DEBUG
            print("UNREEL blocked", url.absoluteString)
            #endif
            decisionHandler(.cancel)
            showBlocked()
            if !hasLoaded { recoverFromBlockedStart() }
            return
        }
        decisionHandler(Self.allowWithoutAppLinks)
    }

    // Links with target=_blank.
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = action.request.url {
            if platform.keepsInApp(url) {
                webView.load(action.request)
            } else {
                openOutside(url)
            }
        }
        return nil
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        #if DEBUG
        Timing.mark("commit")
        #endif
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        #if DEBUG
        Timing.mark("finish")
        #endif
        loadError = nil
        if !hasLoaded {
            // Usually Blocker.js reports content before this. If it doesn't
            // (a sparse login page), sites that draw with JavaScript after
            // the HTML finishes get a moment before the page is revealed.
            Task {
                try? await Task.sleep(for: .milliseconds(700))
                reveal()
            }
        }
        #if DEBUG
        print("UNREEL loaded", webView.url?.absoluteString ?? "nil")
        runProbe(after: .seconds(8))
        #endif
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let error = error as NSError
        // Cancelled loads (our own blocking, or a newer tap) aren't failures.
        guard error.code != NSURLErrorCancelled, error.code != 102 /* frame load interrupted */ else { return }
        if !hasLoaded { loadError = error.localizedDescription }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }
}

// MARK: - Messages from Blocker.js

extension WebSession: WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else { return }
        switch body["type"] as? String {
        case "blocked":
            showBlocked()
        case "painted":
            reveal()
        case "timing":
            #if DEBUG
            Timing.mark("js \(body["name"] as? String ?? "") page+\(body["t"] as? Int ?? -1)")
            #endif
        case "route":
            #if DEBUG
            print("UNREEL route", body["from"] as? String ?? "", "->", body["href"] as? String ?? "")
            runProbe(after: .seconds(4))
            #endif
        default:
            break
        }
    }
}

/// WKUserContentController retains its handlers; this breaks the cycle.
private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}

// MARK: - Edge colours

extension WebSession {
    func sampleEdges() async {
        let bounds = webView.bounds
        guard hasLoaded, webView.window != nil, bounds.width > 0, bounds.height > 8 else { return }
        let top = await edgeColour(at: 2)
        let bottom = await edgeColour(at: bounds.height - 3)
        #if DEBUG
        if top != topColor || bottom != bottomColor {
            print("UNREEL edges", top.map { "\($0)" } ?? "nil", "/", bottom.map { "\($0)" } ?? "nil")
        }
        #endif
        if let top, top != topColor { topColor = top }
        if let bottom, bottom != bottomColor { bottomColor = bottom }
    }

    /// The most common colour along a 1-point row of the rendered page.
    private func edgeColour(at y: CGFloat) async -> UIColor? {
        let config = WKSnapshotConfiguration()
        config.rect = CGRect(x: 0, y: y, width: webView.bounds.width, height: 1)
        config.snapshotWidth = 48
        config.afterScreenUpdates = false
        guard let image = try? await webView.takeSnapshot(configuration: config),
              let cgImage = image.cgImage else { return nil }
        return Self.dominantColour(in: cgImage)
    }

    private static func dominantColour(in image: CGImage) -> UIColor? {
        let width = image.width
        var pixels = [UInt8](repeating: 0, count: width * 4)
        guard let context = CGContext(
            data: &pixels, width: width, height: 1, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: 1))
        var counts: [UInt32: Int] = [:]
        for i in 0..<width {
            let key = UInt32(pixels[i * 4]) << 16 | UInt32(pixels[i * 4 + 1]) << 8 | UInt32(pixels[i * 4 + 2])
            counts[key, default: 0] += 1
        }
        guard let (key, _) = counts.max(by: { $0.value < $1.value }) else { return nil }
        return UIColor(
            red: CGFloat(key >> 16 & 0xFF) / 255,
            green: CGFloat(key >> 8 & 0xFF) / 255,
            blue: CGFloat(key & 0xFF) / 255,
            alpha: 1
        )
    }
}

#if DEBUG
extension WebSession {
    /// `-probe64 <base64 JS>` evaluates JS a few seconds after each load or
    /// in-page navigation and prints the result, for checking selectors from
    /// the command line. Base64 because launch arguments get parsed as plists.
    func runProbe(after delay: Duration) {
        guard let b64 = UserDefaults.standard.string(forKey: "probe64"),
              let data = Data(base64Encoded: b64),
              let probe = String(data: data, encoding: .utf8) else { return }
        Task {
            try? await Task.sleep(for: delay)
            let result = try? await webView.evaluateJavaScript(probe)
            print("UNREEL probe \(webView.url?.absoluteString ?? "") => \(result.map { "\($0)" } ?? "nil")")
        }
    }
}
#endif

struct IdentifiableURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}
