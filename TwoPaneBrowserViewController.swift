import UIKit
import WebKit

final class TwoPaneBrowserViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {

    enum Pane: String { case L, R }

    // MARK: - Public
    convenience init(startURL: URL) {
        self.init()
        self.startURL = startURL
    }

    // MARK: - Private
    private var startURL: URL?
    private lazy var left = makeWebView(pane: .L)
    private lazy var right = makeWebView(pane: .R)

    // Guard flags to prevent infinite mirror loops.
    private var isProgrammaticLoad = false
    private var ignoreNextLeft = false
    private var ignoreNextRight = false

    // A lightweight “transaction id” to tag mirrored loads
    private func mirrorQueryStamp() -> String {
        String(Int(Date().timeIntervalSince1970 * 1000))
    }

    private let syncHandlerName = "syncBridge"

    // MARK: - Lifecycle
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        layoutWebViewsSideBySide()
        loadInitial()
    }

    // MARK: - Setup
    private func makeWebView(pane: Pane) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsAirPlayForMediaPlayback = true
        config.suppressesIncrementalRendering = false
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        // Inject sync.js
        let js = SyncJS.source
        let userScript = WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        config.userContentController.addUserScript(userScript)
        config.userContentController.add(self, name: syncHandlerName)

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.translatesAutoresizingMaskIntoConstraints = false
        wv.scrollView.decelerationRate = .normal
        // Identify the pane for JS
        wv.evaluateJavaScript("window.__pane = '\(pane.rawValue)'", completionHandler: nil)
        // Improve link hit-testing
        wv.allowsBackForwardNavigationGestures = true
        return wv
    }

    private func layoutWebViewsSideBySide() {
        view.addSubview(left)
        view.addSubview(right)

        // Maintain the “original” feel: two equal panes, full height, 1px divider gutter
        // If you previously used a fixed aspect, set height constraints accordingly.
        let gutter: CGFloat = 1.0

        NSLayoutConstraint.activate([
            left.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            left.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            left.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            right.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            right.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            right.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            right.leadingAnchor.constraint(equalTo: left.trailingAnchor, constant: gutter),
            left.widthAnchor.constraint(equalTo: right.widthAnchor)
        ])
    }

    private func loadInitial() {
        guard let url = startURL else { return }
        let req = URLRequest(url: url)
        left.load(req)
        right.load(req)
    }

    // MARK: - Mirroring helpers

    private func mirror(_ from: WKWebView, to other: WKWebView, with url: URL) {
        // Avoid ping-pong: tag the request with a “mirror” parameter.
        var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var q = comps?.queryItems ?? []
        q.removeAll { $0.name == "_mirror" }
        q.append(URLQueryItem(name: "_mirror", value: mirrorQueryStamp()))
        comps?.queryItems = q

        guard let finalURL = comps?.url else { return }
        isProgrammaticLoad = true
        if from == left {
            ignoreNextRight = true
        } else {
            ignoreNextLeft = true
        }
        other.load(URLRequest(url: finalURL))
    }

    private func isMirrored(_ navigationAction: WKNavigationAction) -> Bool {
        guard let url = navigationAction.request.url,
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = comps.queryItems else { return false }
        return items.contains { $0.name == "_mirror" }
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {

        // Allow “about:blank” inits
        if navigationAction.request.url?.absoluteString == "about:blank" {
            decisionHandler(.allow)
            return
        }

        // Handle target=_blank by loading in the same view (and mirroring).
        if navigationAction.targetFrame == nil {
            // Open in the same webView
            if let url = navigationAction.request.url {
                // Mirror to the sibling too, unless this was already mirrored
                if !isMirrored(navigationAction) {
                    if webView == left, !ignoreNextLeft {
                        mirror(left, to: right, with: url)
                    } else if webView == right, !ignoreNextRight {
                        mirror(right, to: left, with: url)
                    }
                }
                webView.load(URLRequest(url: url))
                decisionHandler(.cancel)
                return
            }
        }

        // Normal navigation: mirror if user-initiated and not already mirrored
        let isUserGesture = navigationAction.navigationType != .other || navigationAction.shouldPerformDownload == true

        if isUserGesture, !isMirrored(navigationAction) {
            if let url = navigationAction.request.url {
                if webView == left, !ignoreNextLeft {
                    mirror(left, to: right, with: url)
                } else if webView == right, !ignoreNextRight {
                    mirror(right, to: left, with: url)
                }
            }
        }

        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Reset suppression flags after a successful load
        isProgrammaticLoad = false
        if webView == left { ignoreNextLeft = false } else { ignoreNextRight = false }

        // Install the pane on the JS side explicitly after load as well (belt & suspenders)
        let pane: Pane = (webView == left ? .L : .R)
        webView.evaluateJavaScript("window.__pane = '\(pane.rawValue)'; window.__bridgeReady && window.__bridgeReady();", completionHandler: nil)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // Reload on crash to keep both sides alive
        webView.reload()
    }

    // MARK: - WKUIDelegate
    // Needed to allow JS window.open and other UI events to resolve into the same view
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil {
            webView.load(navigationAction.request)
        }
        return nil
    }

    // MARK: - JS Bridge (WKScriptMessageHandler)
    // Receives scroll / form / click broadcasts from sync.js and mirrors them
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == syncHandlerName else { return }
        guard let body = message.body as? [String: Any], let kind = body["kind"] as? String else { return }

        switch kind {
        case "log":
            // Optional: print(String(describing: body["msg"]))
            break

        case "navigate":
            guard let urlString = body["url"] as? String, let url = URL(string: urlString) else { return }
            let sender = (message.webView == left ? left : right)
            let other  = (sender == left ? right : left)
            if sender == left, !ignoreNextLeft {
                mirror(left, to: other, with: url)
                sender?.load(URLRequest(url: url))
            } else if sender == right, !ignoreNextRight {
                mirror(right, to: other, with: url)
                sender?.load(URLRequest(url: url))
            }

        case "scroll":
            guard let x = body["x"] as? CGFloat, let y = body["y"] as? CGFloat else { return }
            let sender = (message.webView == left ? left : right)
            let other  = (sender == left ? right : left)
            // Reflect scroll position
            other?.scrollView.setContentOffset(CGPoint(x: x, y: y), animated: false)

        case "input":
            // Mirror simple text inputs
            guard let selector = body["selector"] as? String, let value = body["value"] as? String else { return }
            let js = """
            (function(){
                const el = document.querySelector(\(String(reflecting: selector)));
                if (!el) return;
                el.value = \(String(reflecting: value));
                el.dispatchEvent(new Event('input', {bubbles:true}));
                el.dispatchEvent(new Event('change', {bubbles:true}));
            })();
            """
            let other  = (message.webView == left ? right : left)
            other.evaluateJavaScript(js, completionHandler: nil)

        default:
            break
        }
    }
}

// MARK: - sync.js embedded
private enum SyncJS {
    // Full JS is provided below in SyncJS.source
    static let source: String = {
        return SyncJSCode
    }()
}
