import Foundation
import SwiftData

enum DownloadState: String, Codable {
    case queued
    case probing
    case downloading
    case paused
    case completed
    case failed
    case merging
    case scheduled
}

enum DownloadPriority: Int, Codable, CaseIterable {
    case low = 0
    case normal = 1
    case high = 2

    var label: String {
        switch self {
        case .low: "Low"
        case .normal: "Normal"
        case .high: "High"
        }
    }
}

enum DownloadCategory: String, Codable, CaseIterable {
    case documents = "Documents"
    case videos = "Videos"
    case music = "Music"
    case apps = "Applications"
    case archives = "Archives"
    case images = "Images"
    case other = "Other"

    static func categorize(filename: String) -> DownloadCategory {
        let ext = (filename as NSString).pathExtension.lowercased()
        switch ext {
        case "pdf", "doc", "docx", "txt", "rtf", "xls", "xlsx", "ppt", "pptx", "csv":
            return .documents
        case "mp4", "mkv", "avi", "mov", "wmv", "flv", "webm":
            return .videos
        case "mp3", "flac", "aac", "wav", "ogg", "m4a", "wma":
            return .music
        case "dmg", "pkg", "app", "exe", "msi", "deb", "rpm":
            return .apps
        case "zip", "rar", "7z", "tar", "gz", "bz2", "xz", "iso":
            return .archives
        case "jpg", "jpeg", "png", "gif", "bmp", "svg", "webp", "tiff":
            return .images
        default:
            return .other
        }
    }
}

@Model
final class DownloadTask {
    @Attribute(.unique) var id: UUID
    var url: String
    var fileName: String
    var fileSize: Int64
    var savePath: String
    var stateRaw: String
    var priorityRaw: Int
    var categoryRaw: String
    var dateAdded: Date
    var dateCompleted: Date?
    var segmentCount: Int
    var etag: String?
    var lastModified: String?
    var supportsRange: Bool
    var errorMessage: String?
    var scheduledDate: Date?
    var expectedChecksum: String?
    var speedLimit: Int64 // bytes per second, 0 = unlimited
    var openOnComplete: Bool
    var showInFinderOnComplete: Bool

    @Relationship(deleteRule: .cascade)
    var segments: [SegmentRecord]

    var state: DownloadState {
        get { DownloadState(rawValue: stateRaw) ?? .queued }
        set { stateRaw = newValue.rawValue }
    }

    var priority: DownloadPriority {
        get { DownloadPriority(rawValue: priorityRaw) ?? .normal }
        set { priorityRaw = newValue.rawValue }
    }

    var category: DownloadCategory {
        get { DownloadCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }

    var isActive: Bool {
        state == .downloading || state == .probing || state == .merging
    }

    var bytesDownloaded: Int64 {
        segments.reduce(0) { $0 + $1.bytesDownloaded }
    }

    var progress: Double {
        if state == .completed { return 1.0 }
        guard fileSize > 0 else { return 0 }
        return min(Double(bytesDownloaded) / Double(fileSize), 1.0)
    }

    init(
        url: String,
        fileName: String,
        fileSize: Int64 = 0,
        savePath: String,
        segmentCount: Int = 0
    ) {
        self.id = UUID()
        self.url = url
        self.fileName = fileName
        self.fileSize = fileSize
        self.savePath = savePath
        self.stateRaw = DownloadState.queued.rawValue
        self.priorityRaw = DownloadPriority.normal.rawValue
        self.categoryRaw = DownloadCategory.categorize(filename: fileName).rawValue
        self.dateAdded = Date()
        self.segmentCount = segmentCount
        self.supportsRange = false
        self.speedLimit = 0
        self.openOnComplete = false
        self.showInFinderOnComplete = false
        self.segments = []
    }
}
