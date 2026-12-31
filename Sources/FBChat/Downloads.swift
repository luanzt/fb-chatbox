import AppKit
import WebKit

/// Downloads from the page (photos from the viewer, files sent in chats) go to
/// ~/Downloads under a name that doesn't replace an existing file.
@MainActor
final class Downloads: NSObject, WKDownloadDelegate {
    private let notifier: Notifier
    private var destinations: [ObjectIdentifier: URL] = [:]

    init(notifier: Notifier) {
        self.notifier = notifier
    }

    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String
    ) async -> URL? {
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let file = Self.unusedFile(in: folder, named: suggestedFilename)
        destinations[ObjectIdentifier(download)] = file
        return file
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let file = destinations.removeValue(forKey: ObjectIdentifier(download)) else { return }
        // Bounces the Downloads stack in the Dock, as Safari's downloads do.
        DistributedNotificationCenter.default().post(name: .init("com.apple.DownloadFileFinished"), object: file.path)
        notifier.postDownload(file)
    }

    func download(_ download: WKDownload, didFailWithError error: any Error, resumeData: Data?) {
        destinations.removeValue(forKey: ObjectIdentifier(download))
    }

    static func unusedFile(in folder: URL, named suggested: String) -> URL {
        var name = suggested.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        if name.trimmingCharacters(in: .whitespaces).isEmpty || name.hasPrefix(".") { name = "download" + name }
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var file = folder.appending(path: name)
        var copy = 2
        while FileManager.default.fileExists(atPath: file.path) {
            file = folder.appending(path: ext.isEmpty ? "\(base) (\(copy))" : "\(base) (\(copy)).\(ext)")
            copy += 1
        }
        return file
    }
}
