import Foundation

enum FormatUtils {
    static func fileSize(_ bytes: Int64) -> String {
        if bytes < 0 { return "Unknown" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }

    static func speed(_ bytesPerSecond: Double) -> String {
        if bytesPerSecond <= 0 { return "0 B/s" }
        if bytesPerSecond < 1024 {
            return String(format: "%.0f B/s", bytesPerSecond)
        } else if bytesPerSecond < 1_048_576 {
            return String(format: "%.1f KB/s", bytesPerSecond / 1024)
        } else if bytesPerSecond < 1_073_741_824 {
            return String(format: "%.2f MB/s", bytesPerSecond / 1_048_576)
        } else {
            return String(format: "%.2f GB/s", bytesPerSecond / 1_073_741_824)
        }
    }

    static func timeRemaining(_ seconds: TimeInterval) -> String {
        if seconds <= 0 || seconds.isInfinite || seconds.isNaN { return "--" }

        let hrs = Int(seconds) / 3600
        let mins = (Int(seconds) % 3600) / 60
        let secs = Int(seconds) % 60

        if hrs > 0 {
            return String(format: "%dh %02dm", hrs, mins)
        } else if mins > 0 {
            return String(format: "%dm %02ds", mins, secs)
        } else {
            return String(format: "%ds", secs)
        }
    }

    static func progress(_ fraction: Double) -> String {
        String(format: "%.1f%%", fraction * 100)
    }
}
