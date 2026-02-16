import Foundation
import SwiftData
import UserNotifications
import AppKit

@Observable
final class DownloadEngine: @unchecked Sendable {
    private(set) var activeDownloads: [UUID: ActiveDownload] = [:]
    private let prober = HTTPProber()
    private let limiter: BandwidthLimiter
    private let queue = DispatchQueue(label: "com.speeddl.engine", attributes: .concurrent)
    private var downloadTasks: [UUID: Task<Void, Never>] = [:]

    var totalSpeed: Double {
        activeDownloads.values.reduce(0) { $0 + $1.speedTracker.currentSpeed }
    }

    var activeCount: Int {
        activeDownloads.values.filter { $0.state == .downloading }.count
    }

    init() {
        self.limiter = BandwidthLimiter(bytesPerSecond: AppSettings.shared.globalSpeedLimit)
    }

    // MARK: - Public API

    func probe(url: URL) async throws -> ProbeResult {
        try await prober.probe(url: url)
    }

    func startDownload(task: DownloadTask, modelContext: ModelContext) {
        let taskId = task.id
        guard activeDownloads[taskId] == nil else { return }

        let active = ActiveDownload(task: task)
        activeDownloads[taskId] = active

        let downloadJob = Task {
            await self.runDownload(taskId: taskId, modelContext: modelContext)
        }
        downloadTasks[taskId] = downloadJob
    }

    func pauseDownload(taskId: UUID) async {
        guard let active = activeDownloads[taskId] else { return }
        active.state = .paused
        active.downloader?.pause()
        downloadTasks[taskId]?.cancel()
        downloadTasks[taskId] = nil
    }

    func resumeDownload(task: DownloadTask, modelContext: ModelContext) {
        let taskId = task.id
        if let existing = activeDownloads[taskId] {
            existing.state = .downloading
        } else {
            // Re-create ActiveDownload (e.g. after app restart)
            let active = ActiveDownload(task: task)
            active.state = .downloading
            activeDownloads[taskId] = active
        }

        let downloadJob = Task {
            await self.runDownload(taskId: taskId, modelContext: modelContext)
        }
        downloadTasks[taskId] = downloadJob
    }

    func cancelDownload(taskId: UUID) async {
        activeDownloads[taskId]?.downloader?.cancel()
        downloadTasks[taskId]?.cancel()
        downloadTasks[taskId] = nil

        if let active = activeDownloads[taskId] {
            FileAssembler.cleanupTempFiles(segments: active.segments)
        }
        activeDownloads[taskId] = nil
    }

    func setSpeedLimit(_ bytesPerSecond: Int64) async {
        await limiter.setLimit(bytesPerSecond: bytesPerSecond)
        AppSettings.shared.globalSpeedLimit = bytesPerSecond
    }

    func applySpeedLimit(taskId: UUID, bytesPerSecond: Int64) {
        activeDownloads[taskId]?.downloader?.setSpeedLimit(bytesPerSecond)
    }

    // MARK: - Download Execution

    private func runDownload(taskId: UUID, modelContext: ModelContext) async {
        guard let active = activeDownloads[taskId] else { return }
        let task = active.task

        guard let url = URL(string: task.url) else {
            active.state = .failed
            task.state = .failed
            task.errorMessage = "Invalid URL"
            return
        }

        do {
            var effectiveURL = url
            var segmentCount = task.segmentCount

            // Phase 1: Probe — skip if we already have file info from a previous attempt
            if task.fileSize <= 0 {
                active.state = .probing
                task.state = .probing

                let probe = try await prober.probe(url: url)

                task.fileSize = probe.fileSize
                task.supportsRange = probe.supportsRange
                task.etag = probe.etag
                task.lastModified = probe.lastModified

                if task.fileName.isEmpty || task.fileName == "download" {
                    task.fileName = probe.fileName
                    task.category = DownloadCategory.categorize(filename: probe.fileName)
                }

                if probe.supportsRange {
                    let verified = await prober.verifyRangeSupport(url: url)
                    task.supportsRange = verified
                }

                if task.segmentCount > 0 {
                    segmentCount = task.supportsRange ? task.segmentCount : 1
                } else if task.supportsRange && task.fileSize > 0 {
                    segmentCount = AppSettings.segmentCount(
                        forFileSize: task.fileSize,
                        singleConnectionSpeed: probe.singleConnectionSpeed
                    )
                    task.segmentCount = segmentCount
                } else {
                    segmentCount = 1
                    task.segmentCount = 1
                }

                effectiveURL = probe.redirectedURL ?? url
            } else {
                // Already probed — reuse stored info, URLSession follows redirects
                if task.segmentCount <= 0 && task.supportsRange && task.fileSize > 0 {
                    // Auto mode — calculate from file size heuristic
                    segmentCount = AppSettings.segmentCount(
                        forFileSize: task.fileSize,
                        singleConnectionSpeed: 0
                    )
                    task.segmentCount = segmentCount
                } else {
                    segmentCount = task.supportsRange ? max(task.segmentCount, 1) : 1
                }
            }

            // Phase 2: Download
            active.state = .downloading
            task.state = .downloading

            let downloader = SegmentedDownloader(bandwidthLimiter: limiter)
            active.downloader = downloader
            if task.speedLimit > 0 {
                downloader.setSpeedLimit(task.speedLimit)
            }

            // Create segment layout (deterministic from fileSize + segmentCount)
            var segments = downloader.createSegments(
                fileSize: max(task.fileSize, 1),
                segmentCount: segmentCount,
                taskId: taskId
            )

            // Restore progress from existing temp files (resume support)
            let fm = FileManager.default
            var alreadyDownloaded: Int64 = 0
            for i in 0..<segments.count {
                if fm.fileExists(atPath: segments[i].tempFilePath),
                   let attrs = try? fm.attributesOfItem(atPath: segments[i].tempFilePath),
                   let size = attrs[.size] as? Int64, size > 0 {
                    segments[i].bytesDownloaded = size
                    alreadyDownloaded += size
                    if size >= segments[i].totalBytes {
                        segments[i].state = .completed
                    }
                }
            }

            active.segments = segments
            active.speedTracker.start(initialBytes: alreadyDownloaded)

            // Set up progress callbacks
            downloader.onSegmentProgress = { [weak active] index, bytes, speed in
                guard let active else { return }
                if index < active.segments.count {
                    active.segments[index].bytesDownloaded = bytes
                    active.segments[index].speed = speed
                }
                let total = active.segments.reduce(0) { $0 + $1.bytesDownloaded }
                let remaining = task.fileSize - total
                active.speedTracker.update(totalBytes: total, remaining: remaining)
            }

            downloader.onSegmentComplete = { [weak active] index in
                guard let active else { return }
                if index < active.segments.count {
                    active.segments[index].state = .completed
                }
            }

            downloader.onSegmentFailed = { [weak active] index, error in
                guard let active else { return }
                if index < active.segments.count {
                    active.segments[index].state = .failed
                }
            }

            downloader.onTotalProgress = { _ in }

            try await downloader.download(
                url: effectiveURL,
                segments: segments,
                etag: task.etag
            )

            // Phase 3: Merge
            active.state = .merging
            task.state = .merging

            let finalSegments = downloader.getSegments()
            let destPath = "\(task.savePath)/\(task.fileName)"

            try FileAssembler.assemble(
                segments: finalSegments,
                to: destPath,
                expectedSize: task.fileSize
            )

            FileAssembler.cleanupTempFiles(segments: finalSegments)

            // Done!
            active.state = .completed
            task.state = .completed
            task.dateCompleted = Date()
            active.speedTracker.reset()

            let filePath = "\(task.savePath)/\(task.fileName)"
            let fileName = task.fileName
            let savePath = task.savePath
            let shouldOpen = task.openOnComplete
            let shouldShowInFinder = task.showInFinderOnComplete
            let completedTaskId = taskId

            DispatchQueue.main.async {
                // Post completion notification for the UI
                NotificationCenter.default.post(
                    name: .downloadCompleted,
                    object: completedTaskId
                )

                if AppSettings.shared.showNotifications {
                    self.sendCompletionNotification(fileName: fileName)
                }

                if shouldOpen {
                    NSWorkspace.shared.open(URL(fileURLWithPath: filePath))
                }
                if shouldShowInFinder {
                    NSWorkspace.shared.selectFile(filePath, inFileViewerRootedAtPath: savePath)
                }
            }

        } catch is CancellationError {
            active.state = .paused
            task.state = .paused
        } catch {
            active.state = .failed
            task.state = .failed
            task.errorMessage = error.localizedDescription
        }

        downloadTasks[taskId] = nil
    }

    private func sendCompletionNotification(fileName: String) {
        let content = UNMutableNotificationContent()
        content.title = "Download Complete"
        content.body = fileName
        content.sound = AppSettings.shared.playSoundOnComplete ? .default : nil

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}

@Observable
final class ActiveDownload: Identifiable, @unchecked Sendable {
    let id: UUID
    let task: DownloadTask
    var state: DownloadState
    var segments: [LiveSegment]
    var speedTracker = SpeedTracker()
    var downloader: SegmentedDownloader?

    var progress: Double {
        guard task.fileSize > 0 else { return 0 }
        let downloaded = segments.reduce(0) { $0 + $1.bytesDownloaded }
        return Double(downloaded) / Double(task.fileSize)
    }

    var totalDownloaded: Int64 {
        segments.reduce(0) { $0 + $1.bytesDownloaded }
    }

    init(task: DownloadTask) {
        self.id = task.id
        self.task = task
        self.state = .queued
        self.segments = []
    }
}
