import AppKit
import FBChatCore
import WebKit

/// The Messenger window: facebook.com/messages in a WKWebView, kept on the chats.
/// Closing it only hides it, so messages keep arriving and notifying.
@MainActor
final class MessengerWindowController: NSWindowController, NSWindowDelegate {
    static let home = URL(string: "https://www.facebook.com/messages/")!
    private static let zoomKey = "pageZoom"
    private static let offlineCodes: Set<Int> = [
        NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorTimedOut,
        NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost, NSURLErrorDNSLookupFailed,
    ]

    let webView: WKWebView
    private let notifier: Notifier
    private let downloads: Downloads
    private let spinner = NSProgressIndicator()
    private var popups: [PopupWindowController] = []
    private var sleptAt: Date?
    private var retry: Task<Void, Never>?

    init(notifier: Notifier) {
        self.notifier = notifier
        downloads = Downloads(notifier: notifier)

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.preferences.isElementFullscreenEnabled = true
        PageScripts.install(in: configuration.userContentController)
        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.customUserAgent = AppUserAgent.value
        webView.underPageBackgroundColor = Theme.base
        webView.allowsBackForwardNavigationGestures = false
        webView.isInspectable = UserDefaults.standard.bool(forKey: "inspectable")
        let zoom = UserDefaults.standard.double(forKey: Self.zoomKey)
        webView.pageZoom = zoom > 0 ? zoom : 1
        // WebKit paints white until the page's first frame; fade in after it.
        // Transparent rather than hidden: a hidden view makes the page hidden too.
        webView.alphaValue = 0

        let content = NSView()
        webView.frame = content.bounds
        webView.autoresizingMask = [.width, .height]
        content.addSubview(webView)
        spinner.style = .spinning
        spinner.controlSize = .regular
        spinner.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: content.centerYAnchor),
        ])
        spinner.startAnimation(nil)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1120, height: 780),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "ChatBox"
        // The title (with the unread count) stays for the Window menu and
        // Mission Control; the title bar itself shows only the traffic lights.
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Theme.base
        window.minSize = NSSize(width: 520, height: 420)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.contentView = content
        if !window.setFrameUsingName("Messenger") { window.center() }
        window.setFrameAutosaveName("Messenger")
        super.init(window: window)

        window.delegate = self
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.configuration.userContentController.add(ScriptMessageProxy(self), name: "fbchat")
        observeSleep()
        webView.load(URLRequest(url: Self.home))
        // Facebook's load event can wait on slow resources; show what has painted.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            self?.reveal()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func showMessenger() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func messageNotificationClicked(_ id: Int) {
        showMessenger()
        webView.evaluateJavaScript("window.__fbchatClicked?.(\(id))")
    }

    // MARK: Window

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender.styleMask.contains(.fullScreen) {
            NSApp.hide(nil)
        } else {
            sender.orderOut(nil)
        }
        return false
    }

    func windowDidBecomeKey(_ notification: Notification) {
        notifier.clearMessages()
    }

    // MARK: Menu actions

    @objc func reloadPage(_ sender: Any?) {
        webView.reload()
    }

    @objc func zoomIn(_ sender: Any?) { setZoom(webView.pageZoom + 0.1) }
    @objc func zoomOut(_ sender: Any?) { setZoom(webView.pageZoom - 0.1) }
    @objc func actualSize(_ sender: Any?) { setZoom(1) }

    @objc func searchChats(_ sender: Any?) { command("search") }
    @objc func newMessage(_ sender: Any?) { command("new") }
    @objc func nextChat(_ sender: Any?) { command("step", 1) }
    @objc func previousChat(_ sender: Any?) { command("step", -1) }
    @objc func openChat(_ sender: NSMenuItem) { command("open", sender.tag) }
    @objc func showMessengerWindow(_ sender: Any?) { showMessenger() }

    private func setZoom(_ zoom: CGFloat) {
        let zoom = min(max((zoom * 10).rounded() / 10, 0.5), 2)
        webView.pageZoom = zoom
        UserDefaults.standard.set(zoom, forKey: Self.zoomKey)
    }

    private func command(_ name: String, _ argument: Int = 0) {
        showMessenger()
        webView.evaluateJavaScript("window.__fbchatCommand?.('\(name)', \(argument))")
    }

    // MARK: Page messages

    func receive(_ message: WKScriptMessage) {
        // Only Facebook's own pages talk to the app.
        guard LinkPolicy.isAppHost(message.frameInfo.securityOrigin.host),
              let body = message.body as? [String: Any], let type = body["type"] as? String
        else { return }
        switch type {
        case "notify":
            guard let id = body["id"] as? Int else { return }
            notifier.postMessage(
                id: id,
                title: body["title"] as? String ?? "ChatBox",
                body: body["body"] as? String ?? "",
                icon: (body["icon"] as? String).flatMap(URL.init(string:))
            )
        case "unread":
            setUnread(body["count"] as? Int ?? 0)
        case "open":
            guard let url = (body["url"] as? String).flatMap(URL.init(string:)),
                  ["http", "https"].contains(url.scheme?.lowercased() ?? "")
            else { return }
            WebUI.openInBrowser(url)
        case "download":
            guard let url = (body["url"] as? String).flatMap(URL.init(string:)),
                  url.scheme?.lowercased() == "https", LinkPolicy.isAppHost(url.host)
            else { return }
            webView.startDownload(using: URLRequest(url: url)) { [downloads] download in
                download.delegate = downloads
            }
        default:
            break
        }
    }

    private func setUnread(_ count: Int) {
        NSApp.dockTile.badgeLabel = count > 0 ? String(count) : nil
        window?.title = count > 0 ? "ChatBox (\(count))" : "ChatBox"
    }

    // MARK: Loading

    private func reveal() {
        guard webView.alphaValue < 1 else { return }
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            webView.animator().alphaValue = 1
        }
    }

    private func signedIn() async -> Bool {
        let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        return cookies.contains { $0.name == "c_user" && $0.domain.hasSuffix("facebook.com") }
    }

    private func retryWhenOnline(after error: any Error) {
        let error = error as NSError
        guard error.domain == NSURLErrorDomain, Self.offlineCodes.contains(error.code) else { return }
        retry?.cancel()
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, let self else { return }
            webView.load(URLRequest(url: Self.home))
        }
    }

    /// After a long sleep Messenger's connection is often stale ("Couldn't load
    /// chats"): reload once the network has had a moment to come back.
    private func observeSleep() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sleptAt = Date() }
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let sleptAt = self.sleptAt, Date().timeIntervalSince(sleptAt) > 30 * 60 else { return }
                self.sleptAt = nil
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(3))
                    self?.webView.reload()
                }
            }
        }
    }

    fileprivate func popupClosed(_ popup: PopupWindowController) {
        popups.removeAll { $0 === popup }
    }
}

// MARK: - WKNavigationDelegate

extension MessengerWindowController: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction,
        preferences: WKWebpagePreferences
    ) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        if action.shouldPerformDownload { return (.download, preferences) }
        guard let url = action.request.url else { return (.cancel, preferences) }
        let mainFrame = action.targetFrame?.isMainFrame ?? true
        let signedIn = mainFrame ? await signedIn() : true
        switch LinkPolicy.navigation(url, mainFrame: mainFrame, signedIn: signedIn) {
        case .allow:
            return (.allow, preferences)
        case .download:
            return (.download, preferences)
        case .cancel:
            return (.cancel, preferences)
        case .openInBrowser(let target):
            WebUI.openInBrowser(target)
            return (.cancel, preferences)
        case .showChats:
            Task { [weak self] in self?.webView.load(URLRequest(url: Self.home)) }
            return (.cancel, preferences)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if !response.canShowMIMEType { return .download }
        if response.isForMainFrame,
           let disposition = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition"),
           disposition.lowercased().hasPrefix("attachment") {
            return .download
        }
        return .allow
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = downloads
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = downloads
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        reveal()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        retryWhenOnline(after: error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        retryWhenOnline(after: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if webView.url == nil { webView.load(URLRequest(url: Self.home)) } else { webView.reload() }
    }
}

// MARK: - WKUIDelegate

extension MessengerWindowController: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        switch LinkPolicy.popup(action.request.url) {
        case .openInBrowser(let url):
            WebUI.openInBrowser(url)
            return nil
        case .ignore:
            return nil
        case .inApp:
            let popup = PopupWindowController(configuration: configuration, features: windowFeatures) { [weak self] in
                self?.popupClosed($0)
            }
            popups.append(popup)
            popup.showWindow(nil)
            return popup.webView
        }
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

/// WKUserContentController keeps its handlers strongly; this keeps the window
/// controller out of that cycle.
@MainActor
private final class ScriptMessageProxy: NSObject, WKScriptMessageHandler {
    private weak var target: MessengerWindowController?

    init(_ target: MessengerWindowController) {
        self.target = target
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.receive(message)
    }
}
