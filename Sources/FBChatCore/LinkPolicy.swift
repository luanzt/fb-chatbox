import Foundation

/// Where a URL goes: the window keeps Messenger chats only, the rest of Facebook
/// and the web open in the default browser. Facebook is a single-page app, so
/// moving inside the chats never reaches these checks; only real loads do.
public enum LinkPolicy {
    public enum Decision: Equatable, Sendable {
        case allow
        case openInBrowser(URL)
        /// Load the chats instead (the feed Facebook lands on after logging in).
        case showChats
        case download
        case cancel
    }

    public enum PopupDecision: Equatable, Sendable {
        case inApp
        case openInBrowser(URL)
        case ignore
    }

    static let appHosts = ["facebook.com", "messenger.com", "facebook.net", "fbcdn.net", "fbsbx.com"]
    /// Facebook routes outgoing links through `l.php?u=<target>`.
    static let linkShimHosts = ["l.facebook.com", "lm.facebook.com", "l.messenger.com"]
    /// The chats, their photo viewer and the call windows they open.
    /// Keep in step with IN_APP_PATHS in Resources/inject/page.js.
    static let chatPaths = ["/messages", "/messenger_media", "/groupcall", "/videocall"]
    /// Facebook pages a signed-in session may still need in the window: logging in
    /// again, security checkpoints, consent screens, logging out.
    static let accountPaths = [
        "/login", "/checkpoint", "/two_step_verification", "/two_factor", "/auth",
        "/recover", "/cookie", "/privacy/consent", "/consent", "/dialog", "/logout",
    ]

    public static func isAppHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return appHosts.contains { host == $0 || host.hasSuffix(".\($0)") }
    }

    public static func isChatPage(_ url: URL) -> Bool {
        isWeb(url) && isAppHost(url.host) && chatPaths.contains { hasPathPrefix(url.path, $0) }
    }

    /// The real destination of a Facebook tracking redirect, if `url` is one.
    /// Only a web URL counts, never a `javascript:` or `file:` target smuggled in `u=`.
    public static func unwrapLinkShim(_ url: URL) -> URL? {
        guard isWeb(url), let host = url.host?.lowercased() else { return nil }
        let shim = linkShimHosts.contains(host)
            || (["facebook.com", "www.facebook.com"].contains(host) && url.path == "/l.php")
        guard shim,
              let target = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                  .queryItems?.first(where: { $0.name == "u" })?.value,
              let real = URL(string: target), isWeb(real)
        else { return nil }
        return real
    }

    /// A load in the Messenger window. Frames inside the page (captchas, Facebook's
    /// sandboxed fbsbx.com frames) load as they like; the main frame stays on chats.
    public static func navigation(_ url: URL, mainFrame: Bool, signedIn: Bool) -> Decision {
        switch url.scheme?.lowercased() {
        case "about", "blob", "data": return .allow
        case "mailto", "tel": return .openInBrowser(url)
        case "http", "https": break
        default: return .cancel  // fb://, itms-apps://, javascript: …
        }
        if let real = unwrapLinkShim(url) { return .openInBrowser(real) }
        guard mainFrame else { return .allow }
        guard isAppHost(url.host) else { return .openInBrowser(url) }
        // A photo or file from Facebook's CDN in the main frame is a download link.
        if url.host?.lowercased().hasSuffix("fbcdn.net") == true { return .download }
        guard signedIn else { return .allow }  // login, 2FA and checkpoints all live on facebook.com
        if ["/", "/home.php"].contains(url.path) || url.path.isEmpty { return .showChats }
        if chatPaths.contains(where: { hasPathPrefix(url.path, $0) })
            || accountPaths.contains(where: { hasPathPrefix(url.path, $0) }) {
            return .allow
        }
        return .openInBrowser(url)
    }

    /// A `window.open()` from the page. Messenger opens call windows blank and
    /// fills them in afterwards, so a blank one stays in the app.
    public static func popup(_ url: URL?) -> PopupDecision {
        guard let url, url.absoluteString != "", url.scheme?.lowercased() != "about" else { return .inApp }
        if let real = unwrapLinkShim(url) { return .openInBrowser(real) }
        if isChatPage(url) { return .inApp }
        return isWeb(url) ? .openInBrowser(url) : .ignore
    }

    /// A load inside a popup (call window): chats and calls only.
    public static func popupNavigation(_ url: URL, mainFrame: Bool) -> PopupDecision {
        switch url.scheme?.lowercased() {
        case "about", "blob", "data": return .inApp
        case "http", "https": break
        default: return .ignore
        }
        if let real = unwrapLinkShim(url) { return .openInBrowser(real) }
        if !mainFrame || isChatPage(url) { return .inApp }
        return .openInBrowser(url)
    }

    static func isWeb(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "")
    }

    /// `/messages` matches `/messages` and `/messages/t/1`, `/login` matches
    /// `/login.php`; neither matches `/messagesfoo`.
    static func hasPathPrefix(_ path: String, _ prefix: String) -> Bool {
        path == prefix || path.hasPrefix(prefix + "/") || path.hasPrefix(prefix + ".")
    }
}
