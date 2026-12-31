import Foundation

/// WKWebView's own user agent names no browser, and Facebook then treats parts of
/// Messenger (calls, among others) as unsupported. The app identifies as the
/// Safari release of the WebKit it actually runs. Table and approach from Chatpane
/// (github.com/kristofferR/Chatpane, MIT, src-tauri/src/user_agent.rs).
public enum UserAgent {
    /// WebKit's frozen macOS identity; Safari appends `Version/<v> Safari/605.1.15`.
    static let webKitIdentity =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko)"

    /// WebKit release families (`<major>.<minor>` after the OS prefix of the
    /// framework's `CFBundleVersion`) and the Safari release each shipped as.
    static let safariReleases: [((Int, Int), String)] = [
        ((616, 1), "17.0"), ((616, 2), "17.1"), ((617, 1), "17.2"), ((617, 2), "17.3"),
        ((618, 1), "17.4"), ((618, 2), "17.5"), ((618, 3), "17.6"), ((619, 1), "18.0"),
        ((619, 2), "18.1"), ((620, 1), "18.2"), ((620, 2), "18.3"), ((621, 1), "18.4"),
        ((621, 2), "18.5"), ((621, 3), "18.6"), ((622, 1), "26.0"), ((622, 2), "26.1"),
        ((623, 1), "26.2"), ((623, 2), "26.3"), ((624, 1), "26.4"), ((624, 2), "26.5"),
        ((624, 4), "26.6"), ((625, 1), "27.0"), ((625, 2), "27.2"),
    ]

    /// The Safari version for this engine: Safari's own when it runs the same
    /// WebKit build, else the newest release at or below the engine's build. A
    /// newer Safari on an older macOS brings a WebKit only Safari can load.
    public static func safariVersion(engineBuild: String, safariBuild: String?, safariVersion: String?) -> String? {
        if let safariBuild, let safariVersion, safariBuild == engineBuild, isPlainVersion(safariVersion) {
            return safariVersion
        }
        let parts = engineBuild.split(separator: ".")
        guard parts.count >= 2, let first = Int(parts[0]), let minor = Int(parts[1]) else { return nil }
        let family = (first % 1000, minor)  // the first part is an OS prefix + a three-digit major
        return safariReleases.last { $0.0 <= family }?.1
    }

    public static func string(safariVersion: String) -> String {
        "\(webKitIdentity) Version/\(safariVersion) Safari/605.1.15"
    }

    /// `27`, `27.2` or `27.2.1`: a malformed plist value never injects other tokens.
    static func isPlainVersion(_ version: String) -> Bool {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        return (1...3).contains(parts.count) && parts.allSatisfy { !$0.isEmpty && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }
    }
}
