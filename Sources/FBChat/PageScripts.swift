import FBChatCore
import Foundation
import WebKit

/// The scripts FBChat adds to facebook.com (Resources/inject).
@MainActor
enum PageScripts {
    static func install(in controller: WKUserContentController) {
        let css = String(decoding: try! JSONEncoder().encode(load("theme.css")), as: UTF8.self)
        controller.addUserScript(WKUserScript(
            source: "window.__fbchatCSS = \(css);\n" + load("page.js"),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        // Every frame: Messenger also keeps audio running in a hidden proxy frame.
        controller.addUserScript(WKUserScript(
            source: load("audio-idle.js"),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        ))
    }

    /// From the app bundle (scripts/package.sh copies Resources/inject), or from
    /// the source tree under `swift run`.
    private static func load(_ name: String) -> String {
        let bundled = Bundle.main.resourceURL?.appending(path: "inject/\(name)")
        let source = URL(filePath: #filePath)
            .deletingLastPathComponent()
            .appending(path: "../../Resources/inject/\(name)")
            .standardized
        for url in [bundled, source].compactMap(\.self) {
            if let text = try? String(contentsOf: url, encoding: .utf8) { return text }
        }
        fatalError("Missing inject/\(name): build the app with scripts/package.sh")
    }
}

/// Identifies as the Safari release of the WebKit this process runs (see UserAgent).
enum AppUserAgent {
    static let value: String? = {
        guard let engine = Bundle(identifier: "com.apple.WebKit")?.infoDictionary?["CFBundleVersion"] as? String
        else { return nil }
        let safari = Bundle(path: "/Applications/Safari.app")?.infoDictionary
        return UserAgent.safariVersion(
            engineBuild: engine,
            safariBuild: safari?["CFBundleVersion"] as? String,
            safariVersion: safari?["CFBundleShortVersionString"] as? String
        ).map(UserAgent.string(safariVersion:))
    }()
}
