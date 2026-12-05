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
    /// False until the first page has drawn, so the UI can show a loading
    /// screen instead of a blank web view.
    @Published private(set) var hasLoaded = false
    @Published private(set) var loadError: String?
    @Published var toast: String?
    @Published var externalURL: IdentifiableURL?

    private var observations: [NSKeyValueObservation] = []
    private var toastTask: Task<Void, Never>?

    init(platform: Platform, rules: ActiveRules) {
        self.platform = platform
        self.rules = rules

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default() // keeps you logged in
        config.allowsInlineMediaPlayback = true
        // Present as mobile Safari so sites serve their normal mobile pages
        // and Google sign-in doesn't refuse the embedded browser.
        config.applicationNameForUserAgent = "Version/26.0 Mobile/15E148 Safari/604.1"
        config.userContentController.addUserScript(WKUserScript(
            source: rules.userScriptSource,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))

        webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        config.userContentController.add(WeakScriptHandler(self), name: "unreel")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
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

        var start = rules.homeURL
        #if DEBUG
        // `-url https://...` as a launch argument overrides the start page.
        if let override = UserDefaults.standard.string(forKey: "url").flatMap(URL.init(string:)) {
            start = override
        }
        #endif
        webView.load(URLRequest(url: start))
    }

    func goHome() {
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
            decisionHandler(.cancel)
            showBlocked()
            if webView.url == nil { goHome() }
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

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loadError = nil
        if !hasLoaded {
            // Instagram and YouTube draw with JavaScript after the HTML
            // finishes, so give them a moment before revealing the page.
            Task {
                try? await Task.sleep(for: .milliseconds(700))
                hasLoaded = true
            }
        }
        #if DEBUG
        print("UNREEL loaded", webView.url?.absoluteString ?? "nil")
        // `-probe64 <base64 JS>` evaluates JS a few seconds after each load
        // and prints the result, for checking selectors from the command
        // line. Base64 because launch arguments get parsed as plists.
        guard let b64 = UserDefaults.standard.string(forKey: "probe64"),
              let data = Data(base64Encoded: b64),
              let probe = String(data: data, encoding: .utf8) else { return }
        Task {
            try? await Task.sleep(for: .seconds(8))
            let result = try? await webView.evaluateJavaScript(probe)
            print("UNREEL probe \(webView.url?.absoluteString ?? "") => \(result.map { "\($0)" } ?? "nil")")
        }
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
        guard let body = message.body as? [String: Any], body["type"] as? String == "blocked" else { return }
        showBlocked()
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

struct IdentifiableURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}
