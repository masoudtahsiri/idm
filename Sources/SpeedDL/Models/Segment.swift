import Foundation
import SwiftData

enum SegmentState: String, Codable {
    case pending
    case downloading
    case completed
    case failed
    case paused
}

@Model
final class SegmentRecord {
    @Attribute(.unique) var id: UUID
    var index: Int
    var startByte: Int64
    var endByte: Int64
    var bytesDownloaded: Int64
    var stateRaw: String
    var tempFilePath: String

    var state: SegmentState {
        get { SegmentState(rawValue: stateRaw) ?? .pending }
        set { stateRaw = newValue.rawValue }
    }

    var totalBytes: Int64 {
        endByte - startByte + 1
    }

    var remainingBytes: Int64 {
        totalBytes - bytesDownloaded
    }

    var currentOffset: Int64 {
        startByte + bytesDownloaded
    }

    var progress: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(bytesDownloaded) / Double(totalBytes)
    }

    var isComplete: Bool {
        state == .completed
    }

    init(index: Int, startByte: Int64, endByte: Int64, tempFilePath: String) {
        self.id = UUID()
        self.index = index
        self.startByte = startByte
        self.endByte = endByte
        self.bytesDownloaded = 0
        self.stateRaw = SegmentState.pending.rawValue
        self.tempFilePath = tempFilePath
    }
}

struct LiveSegment: Identifiable {
    let id: UUID
    let index: Int
    let startByte: Int64
    let endByte: Int64
    var bytesDownloaded: Int64
    var state: SegmentState
    var speed: Double
    let tempFilePath: String

    var totalBytes: Int64 { endByte - startByte + 1 }
    var remainingBytes: Int64 { totalBytes - bytesDownloaded }
    var currentOffset: Int64 { startByte + bytesDownloaded }
    var progress: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(bytesDownloaded) / Double(totalBytes)
    }

    init(from record: SegmentRecord) {
        self.id = record.id
        self.index = record.index
        self.startByte = record.startByte
        self.endByte = record.endByte
        self.bytesDownloaded = record.bytesDownloaded
        self.state = record.state
        self.speed = 0
        self.tempFilePath = record.tempFilePath
    }
}
