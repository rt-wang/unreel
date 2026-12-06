import SafariServices
import SwiftUI
import WebKit

/// Hosts a session's long-lived WKWebView. The container is recreated by
/// SwiftUI, the web view inside it is not.
struct WebView: UIViewRepresentable {
    let session: WebSession

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        attach(to: container)
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        if session.webView.superview !== container { attach(to: container) }
    }

    static func dismantleUIView(_ container: UIView, coordinator: ()) {
        container.subviews.forEach { $0.removeFromSuperview() }
    }

    private func attach(to container: UIView) {
        let webView = session.webView
        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.topAnchor.constraint(equalTo: container.topAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        // A session that loaded off screen already has a page: read its edge
        // colours as soon as it has drawn (after the opening animation)
        // instead of at the next once-a-second sample.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            await session.sampleEdges()
        }
    }
}

/// Links to other sites open in a Safari sheet instead of leaving the app.
struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
