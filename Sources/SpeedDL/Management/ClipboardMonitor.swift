import AppKit
import Foundation

@Observable
final class ClipboardMonitor {
    private var timer: Timer?
    private var lastChangeCount: Int = 0

    var detectedURL: URL?
    var onURLDetected: ((URL) -> Void)?

    private let downloadExtensions: Set<String> = [
        "zip", "rar", "7z", "tar", "gz", "bz2", "xz",
        "dmg", "pkg", "iso", "img",
        "mp4", "mkv", "avi", "mov", "wmv", "flv", "webm",
        "mp3", "flac", "aac", "wav", "ogg", "m4a",
        "pdf", "doc", "docx", "xls", "xlsx",
        "exe", "msi", "deb", "rpm", "appimage",
        "jpg", "jpeg", "png", "gif", "bmp", "svg",
    ]

    func start() {
        guard AppSettings.shared.monitorClipboard else { return }
        lastChangeCount = NSPasteboard.general.changeCount

        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.checkClipboard()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func checkClipboard() {
        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount

        guard let content = pasteboard.string(forType: .string),
              let url = URL(string: content.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https" || scheme == "ftp"),
              isDownloadURL(url)
        else { return }

        detectedURL = url
        onURLDetected?(url)
    }

    private func isDownloadURL(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if downloadExtensions.contains(ext) { return true }

        // Check configured extensions
        let configured = AppSettings.shared.capturedFileExtensions
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        return configured.contains(ext)
    }
}
