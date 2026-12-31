import AppKit
import FBChatCore
import WebKit

/// A window the page opens itself: Messenger's call windows, which open blank
/// and load the call afterwards. Anything else they navigate to goes to the browser.
@MainActor
final class PopupWindowController: NSWindowController, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate {
    let webView: WKWebView
    private let onClose: (PopupWindowController) -> Void
    private var titleObservation: NSKeyValueObservation?

    init(configuration: WKWebViewConfiguration, features: WKWindowFeatures, onClose: @escaping (PopupWindowController) -> Void) {
        self.onClose = onClose
        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = AppUserAgent.value
        webView.underPageBackgroundColor = Theme.base
        // WKWebView can report a call window as having no size: keep a usable one.
        let size = NSSize(
            width: max(features.width?.doubleValue ?? 960, 480),
            height: max(features.height?.doubleValue ?? 640, 360)
        )
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "ChatBox"
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Theme.base
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.contentView = webView
        window.center()
        super.init(window: window)
        window.delegate = self
        webView.navigationDelegate = self
        webView.uiDelegate = self
        titleObservation = webView.observe(\.title) { [weak self] webView, _ in
            MainActor.assumeIsolated {
                if let title = webView.title, !title.isEmpty { self?.window?.title = title }
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func windowWillClose(_ notification: Notification) {
        // Ends a call still running in the page.
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
        onClose(self)
    }

    // MARK: WKNavigationDelegate

    func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction,
        preferences: WKWebpagePreferences
    ) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        guard let url = action.request.url else { return (.cancel, preferences) }
        let mainFrame = action.targetFrame?.isMainFrame ?? true
        switch LinkPolicy.popupNavigation(url, mainFrame: mainFrame) {
        case .inApp:
            return (.allow, preferences)
        case .openInBrowser(let target):
            WebUI.openInBrowser(target)
            // A window opened only to carry a link there has nothing left to show.
            if mainFrame, webView.url == nil || webView.url?.scheme == "about" { window?.close() }
            return (.cancel, preferences)
        case .ignore:
            return (.cancel, preferences)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        window?.close()
    }

    // MARK: WKUIDelegate

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = action.request.url { WebUI.openInBrowser(url) }
        return nil
    }

    func webViewDidClose(_ webView: WKWebView) {
        window?.close()
    }

    func webView(
        _ webView: WKWebView,
        decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
        initiatedBy frame: WKFrameInfo,
        type: WKMediaCaptureType
    ) async -> WKPermissionDecision {
        WebUI.mediaCapture(for: origin)
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        await WebUI.openPanel(parameters, for: window)
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
        await WebUI.alert(message, for: window)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await WebUI.confirm(message, for: window)
    }
}
