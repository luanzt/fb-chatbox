import AppKit
import Sparkle

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let notifier = Notifier()
    private var messenger: MessengerWindowController?
    /// Sparkle checks the appcast daily (Info.plist SUScheduledCheckInterval),
    /// verifies the DMG's EdDSA signature, replaces the app and relaunches it.
    private let updater = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        let messenger = MessengerWindowController(notifier: notifier)
        self.messenger = messenger
        notifier.onMessageClick = { [weak messenger] id in messenger?.messageNotificationClicked(id) }
        notifier.start()
        NSApp.mainMenu = MainMenu.build(messenger: messenger, updater: updater)
        messenger.showMessenger()
    }

    /// The Dock icon brings the hidden window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { messenger?.showMessenger() }
        return true
    }

    /// Closing the window keeps the app running for notifications; ⌘Q quits.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }
}
