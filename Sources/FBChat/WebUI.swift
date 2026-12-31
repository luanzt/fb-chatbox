import AppKit
import FBChatCore
import WebKit

/// What the Messenger window and its call windows answer the page the same way:
/// file pickers, alerts, camera and microphone.
@MainActor
enum WebUI {
    static func openPanel(_ parameters: WKOpenPanelParameters, for window: NSWindow?) async -> [URL]? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        let response = if let window { await panel.beginSheetModal(for: window) } else { panel.runModal() }
        return response == .OK ? panel.urls : nil
    }

    static func alert(_ message: String, for window: NSWindow?) async {
        _ = await present(message, buttons: ["OK"], for: window)
    }

    static func confirm(_ message: String, for window: NSWindow?) async -> Bool {
        await present(message, buttons: ["OK", "Cancel"], for: window) == .alertFirstButtonReturn
    }

    /// Calls: Facebook's pages may use the camera and microphone (macOS still asks once).
    static func mediaCapture(for origin: WKSecurityOrigin) -> WKPermissionDecision {
        LinkPolicy.isAppHost(origin.host) && origin.protocol == "https" ? .grant : .deny
    }

    static func openInBrowser(_ url: URL) {
        let target = LinkPolicy.unwrapLinkShim(url) ?? url
        guard ["http", "https", "mailto", "tel"].contains(target.scheme?.lowercased() ?? "") else { return }
        NSWorkspace.shared.open(target)
    }

    private static func present(_ message: String, buttons: [String], for window: NSWindow?) async -> NSApplication.ModalResponse {
        let alert = NSAlert()
        alert.messageText = message
        for title in buttons { alert.addButton(withTitle: title) }
        if let window { return await alert.beginSheetModal(for: window) }
        return alert.runModal()
    }
}
