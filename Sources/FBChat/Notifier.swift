import AppKit
@preconcurrency import UserNotifications

/// macOS notifications for Messenger's messages and FBChat's downloads.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    /// A click on a message notification, with the page's notification id.
    var onMessageClick: ((Int) -> Void)?
    private let center = UNUserNotificationCenter.current()

    func start() {
        center.delegate = self
        // No sound: Messenger plays its own in the page.
        center.requestAuthorization(options: [.alert]) { _, _ in }
    }

    func postMessage(id: Int, title: String, body: String, icon: URL?) {
        Task {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.userInfo = ["message": id]
            if let file = await Self.downloadPicture(icon),
               let picture = try? UNNotificationAttachment(identifier: "picture", url: file) {
                content.attachments = [picture]
            }
            try? await center.add(UNNotificationRequest(identifier: "message-\(id)", content: content, trigger: nil))
        }
    }

    func postDownload(_ file: URL) {
        let content = UNMutableNotificationContent()
        content.title = "Downloaded"
        content.body = file.lastPathComponent
        content.userInfo = ["file": file.path]
        center.add(UNNotificationRequest(identifier: "download-\(UUID())", content: content, trigger: nil))
    }

    /// The window is in use again: what it notified about is on screen.
    func clearMessages() {
        Task {
            let ids = await center.deliveredNotifications()
                .map(\.request.identifier)
                .filter { $0.hasPrefix("message-") }
            center.removeDeliveredNotifications(withIdentifiers: ids)
        }
    }

    /// The sender's picture, or nothing rather than a late notification.
    private nonisolated static func downloadPicture(_ url: URL?) async -> URL? {
        guard let url, ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        guard let (data, response) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 3)),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count < 4_000_000
        else { return nil }
        let ext = switch response.mimeType {
        case "image/png": "png"
        case "image/gif": "gif"
        default: "jpg"
        }
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).\(ext)")
        return (try? data.write(to: file)) == nil ? nil : file
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        let message = info["message"] as? Int
        let file = info["file"] as? String
        await MainActor.run {
            if let file {
                NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: file)])
            } else if let message {
                onMessageClick?(message)
            }
        }
    }
}
