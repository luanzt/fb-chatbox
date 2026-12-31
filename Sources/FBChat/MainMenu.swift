import AppKit
import Sparkle

@MainActor
enum MainMenu {
    static func build(messenger: MessengerWindowController, updater: SPUStandardUpdaterController) -> NSMenu {
        let menu = NSMenu()

        menu.addItem(submenu("ChatBox", [
            item("About ChatBox", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            item("Check for Updates…", #selector(SPUStandardUpdaterController.checkForUpdates(_:)), target: updater),
            .separator(),
            item("Hide ChatBox", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item("Quit ChatBox", #selector(NSApplication.terminate(_:)), "q"),
        ]))

        // Nil targets: the responder chain sends these to the web view.
        menu.addItem(submenu("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "Z"),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Paste and Match Style", #selector(NSTextView.pasteAsPlainText(_:)), "V", [.command, .option]),
            item("Delete", #selector(NSText.delete(_:))),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ]))

        let zoomInAlias = item("Zoom In", #selector(MessengerWindowController.zoomIn(_:)), "=", target: messenger)
        zoomInAlias.isHidden = true
        zoomInAlias.allowsKeyEquivalentWhenHidden = true
        menu.addItem(submenu("View", [
            item("Reload", #selector(MessengerWindowController.reloadPage(_:)), "r", target: messenger),
            .separator(),
            item("Actual Size", #selector(MessengerWindowController.actualSize(_:)), "0", target: messenger),
            item("Zoom In", #selector(MessengerWindowController.zoomIn(_:)), "+", target: messenger),
            zoomInAlias,
            item("Zoom Out", #selector(MessengerWindowController.zoomOut(_:)), "-", target: messenger),
            .separator(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ]))

        var chats: [NSMenuItem] = [
            item("Search Chats", #selector(MessengerWindowController.searchChats(_:)), "k", target: messenger),
            item("New Message", #selector(MessengerWindowController.newMessage(_:)), "n", target: messenger),
            .separator(),
            // "}" and "{" are ⇧] and ⇧[ on most layouts, as in Safari's tab switching.
            item("Next Chat", #selector(MessengerWindowController.nextChat(_:)), "}", target: messenger),
            item("Previous Chat", #selector(MessengerWindowController.previousChat(_:)), "{", target: messenger),
            .separator(),
        ]
        for index in 1...9 {
            let chat = item("Chat \(index)", #selector(MessengerWindowController.openChat(_:)), "\(index)", target: messenger)
            chat.tag = index
            chats.append(chat)
        }
        menu.addItem(submenu("Chat", chats))

        let window = submenu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))),
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
            .separator(),
            item("ChatBox", #selector(MessengerWindowController.showMessengerWindow(_:)), "1", [.command, .option], target: messenger),
            item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))),
        ])
        menu.addItem(window)
        NSApp.windowsMenu = window.submenu

        return menu
    }

    private static func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        item.submenu = menu
        return item
    }

    private static func item(
        _ title: String,
        _ action: Selector,
        _ key: String = "",
        _ modifiers: NSEvent.ModifierFlags = [.command],
        target: AnyObject? = nil
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = key.isEmpty ? [] : modifiers
        item.target = target
        return item
    }
}
