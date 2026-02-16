import Foundation

@Observable
final class AppSettings {
    static let shared = AppSettings()

    var defaultSavePath: String {
        didSet { UserDefaults.standard.set(defaultSavePath, forKey: "defaultSavePath") }
    }
    var maxConcurrentDownloads: Int {
        didSet { UserDefaults.standard.set(maxConcurrentDownloads, forKey: "maxConcurrentDownloads") }
    }
    var defaultSegmentCount: Int {
        didSet { UserDefaults.standard.set(defaultSegmentCount, forKey: "defaultSegmentCount") }
    }
    var globalSpeedLimit: Int64 {
        didSet { UserDefaults.standard.set(globalSpeedLimit, forKey: "globalSpeedLimit") }
    }
    var showNotifications: Bool {
        didSet { UserDefaults.standard.set(showNotifications, forKey: "showNotifications") }
    }
    var playSoundOnComplete: Bool {
        didSet { UserDefaults.standard.set(playSoundOnComplete, forKey: "playSoundOnComplete") }
    }
    var monitorClipboard: Bool {
        didSet { UserDefaults.standard.set(monitorClipboard, forKey: "monitorClipboard") }
    }
    var autoCaptureBrowser: Bool {
        didSet { UserDefaults.standard.set(autoCaptureBrowser, forKey: "autoCaptureBrowser") }
    }
    var capturedFileExtensions: String {
        didSet { UserDefaults.standard.set(capturedFileExtensions, forKey: "capturedFileExtensions") }
    }

    private init() {
        let defaults = UserDefaults.standard
        let downloadsPath = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path ?? "~/Downloads"

        self.defaultSavePath = defaults.string(forKey: "defaultSavePath") ?? downloadsPath
        self.maxConcurrentDownloads = defaults.object(forKey: "maxConcurrentDownloads") as? Int ?? 3
        self.defaultSegmentCount = defaults.object(forKey: "defaultSegmentCount") as? Int ?? 0
        self.globalSpeedLimit = defaults.object(forKey: "globalSpeedLimit") as? Int64 ?? 0
        self.showNotifications = defaults.object(forKey: "showNotifications") as? Bool ?? true
        self.playSoundOnComplete = defaults.object(forKey: "playSoundOnComplete") as? Bool ?? true
        self.monitorClipboard = defaults.object(forKey: "monitorClipboard") as? Bool ?? false
        self.autoCaptureBrowser = defaults.object(forKey: "autoCaptureBrowser") as? Bool ?? true
        self.capturedFileExtensions = defaults.string(forKey: "capturedFileExtensions")
            ?? "zip,rar,7z,tar,gz,dmg,pkg,iso,mp4,mkv,avi,mp3,flac,pdf,exe,msi,deb"
    }

    /// Calculate optimal segment count based on measured single-connection speed.
    /// Logic: if one connection gets X MB/s, and we want to fill the pipe,
    /// we need enough connections to saturate the bandwidth.
    /// Capped by file size (no point having 32 segments for a 2MB file).
    /// Standard segment tiers — snaps to these for consistency
    private static let tiers = [1, 4, 8, 16, 32]

    static func segmentCount(forFileSize size: Int64, singleConnectionSpeed: Double) -> Int {
        guard size > 1_048_576 else { return 1 }

        let maxBySize = max(1, Int(size / 524_288))

        let raw: Int
        if singleConnectionSpeed > 0 {
            // How many connections needed to reach ~125 MB/s (1 Gbps)
            raw = max(4, Int(ceil(125_000_000.0 / singleConnectionSpeed)))
        } else {
            // Fallback: file size heuristic
            switch size {
            case ..<10_485_760: raw = 4
            case ..<104_857_600: raw = 8
            case ..<1_073_741_824: raw = 16
            default: raw = 32
            }
        }

        // Snap to nearest tier (4, 8, 16, 32)
        let snapped = tiers.last { $0 <= raw } ?? tiers.last!
        return min(snapped, maxBySize)
    }
}
