import Foundation
import SwiftData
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

        // Read initial task properties on main actor to avoid threading issues
        let taskURL: String = await MainActor.run { task.url }
        guard let url = URL(string: taskURL) else {
            active.state = .failed
            await MainActor.run {
                task.state = .failed
                task.errorMessage = "Invalid URL"
            }
            return
        }

        do {
            var effectiveURL = url
            var segmentCount = await MainActor.run { task.segmentCount }

            // Read task properties we need
            let initialFileSize = await MainActor.run { task.fileSize }

            // Phase 1: Probe — skip if we already have file info from a previous attempt
            if initialFileSize <= 0 {
                active.state = .probing
                await MainActor.run { task.state = .probing }

                let probe = try await prober.probe(url: url)

                await MainActor.run {
                    task.fileSize = probe.fileSize
                    task.supportsRange = probe.supportsRange
                    task.etag = probe.etag
                    task.lastModified = probe.lastModified

                    if task.fileName.isEmpty || task.fileName == "download" {
                        task.fileName = probe.fileName
                        task.category = DownloadCategory.categorize(filename: probe.fileName)
                    }
                }

                if probe.supportsRange {
                    let verified = await prober.verifyRangeSupport(url: url)
                    await MainActor.run { task.supportsRange = verified }
                }

                // Read updated values after probe
                let (storedSegCount, supportsRange, fileSize) = await MainActor.run {
                    (task.segmentCount, task.supportsRange, task.fileSize)
                }

                if storedSegCount > 0 {
                    segmentCount = supportsRange ? storedSegCount : 1
                } else if supportsRange && fileSize > 0 {
                    segmentCount = AppSettings.segmentCount(
                        forFileSize: fileSize,
                        singleConnectionSpeed: probe.singleConnectionSpeed
                    )
                    await MainActor.run { task.segmentCount = segmentCount }
                } else {
                    segmentCount = 1
                    await MainActor.run { task.segmentCount = 1 }
                }

                effectiveURL = probe.redirectedURL ?? url
            } else {
                // Already probed — reuse stored info, URLSession follows redirects
                let (storedSegCount, supportsRange, fileSize) = await MainActor.run {
                    (task.segmentCount, task.supportsRange, task.fileSize)
                }
                if storedSegCount <= 0 && supportsRange && fileSize > 0 {
                    segmentCount = AppSettings.segmentCount(
                        forFileSize: fileSize,
                        singleConnectionSpeed: 0
                    )
                    await MainActor.run { task.segmentCount = segmentCount }
                } else {
                    segmentCount = supportsRange ? max(storedSegCount, 1) : 1
                }
            }

            // Check for existing file before downloading
            let (currentSavePath, currentFileName) = await MainActor.run {
                (task.savePath, task.fileName)
            }
            let destCheck = "\(currentSavePath)/\(currentFileName)"
            if FileManager.default.fileExists(atPath: destCheck) {
                let choice = await MainActor.run {
                    Self.showFileConflictAlert(fileName: currentFileName, savePath: currentSavePath)
                }
                switch choice {
                case .cancel:
                    active.state = .failed
                    await MainActor.run {
                        task.state = .failed
                        task.errorMessage = "Cancelled — file already exists"
                    }
                    return
                case .overwrite:
                    try? FileManager.default.removeItem(atPath: destCheck)
                case .saveNew:
                    let newName = Self.uniqueFileName(currentFileName, in: currentSavePath)
                    await MainActor.run {
                        task.fileName = newName
                    }
                }
            }

            // Phase 2: Download
            active.state = .downloading
            await MainActor.run { task.state = .downloading }

            // Read task properties needed for download setup
            let (fileSize, speedLimit, etag) = await MainActor.run {
                (task.fileSize, task.speedLimit, task.etag)
            }

            let downloader = SegmentedDownloader(bandwidthLimiter: limiter)
            active.downloader = downloader
            if speedLimit > 0 {
                downloader.setSpeedLimit(speedLimit)
            }

            // Create segment layout (deterministic from fileSize + segmentCount)
            var segments = downloader.createSegments(
                fileSize: max(fileSize, 1),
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
            let capturedFileSize = fileSize
            downloader.onSegmentProgress = { [weak active] index, bytes, speed in
                guard let active else { return }
                if index < active.segments.count {
                    active.segments[index].bytesDownloaded = bytes
                    active.segments[index].speed = speed
                }
                let total = active.segments.reduce(0) { $0 + $1.bytesDownloaded }
                let remaining = capturedFileSize - total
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
                etag: etag
            )

            // Phase 3: Merge
            active.state = .merging
            await MainActor.run { task.state = .merging }

            let finalSegments = downloader.getSegments()
            let (savePath, fileName) = await MainActor.run { (task.savePath, task.fileName) }
            let destPath = "\(savePath)/\(fileName)"

            try FileAssembler.assemble(
                segments: finalSegments,
                to: destPath,
                expectedSize: fileSize
            )

            FileAssembler.cleanupTempFiles(segments: finalSegments)

            // Done!
            active.state = .completed
            active.speedTracker.reset()

            let (shouldOpen, shouldShowInFinder) = await MainActor.run {
                task.state = .completed
                task.dateCompleted = Date()
                try? modelContext.save()
                return (task.openOnComplete, task.showInFinderOnComplete)
            }

            let filePath = destPath
            let completedTaskId = taskId

            await MainActor.run {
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
            await MainActor.run { task.state = .paused }
        } catch {
            active.state = .failed
            await MainActor.run {
                task.state = .failed
                task.errorMessage = error.localizedDescription
            }
        }

        downloadTasks[taskId] = nil
    }

    private func sendCompletionNotification(fileName: String) {
        if AppSettings.shared.playSoundOnComplete {
            NSSound.beep()
        }
    }

    // MARK: - File Conflict

    enum FileConflictChoice {
        case overwrite, saveNew, cancel
    }

    @MainActor
    private static func showFileConflictAlert(fileName: String, savePath: String) -> FileConflictChoice {
        let alert = NSAlert()
        alert.messageText = "File Already Exists"
        alert.informativeText = "\"\(fileName)\" already exists in \(savePath). What would you like to do?"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Overwrite")
        alert.addButton(withTitle: "Save as New File")
        alert.addButton(withTitle: "Cancel")

        let response = alert.runModal()
        switch response {
        case .alertFirstButtonReturn: return .overwrite
        case .alertSecondButtonReturn: return .saveNew
        default: return .cancel
        }
    }

    private static func uniqueFileName(_ name: String, in directory: String) -> String {
        let fm = FileManager.default
        let nsName = name as NSString
        let baseName = nsName.deletingPathExtension
        let ext = nsName.pathExtension

        var counter = 1
        var candidate: String
        repeat {
            if ext.isEmpty {
                candidate = "\(baseName) (\(counter))"
            } else {
                candidate = "\(baseName) (\(counter)).\(ext)"
            }
            counter += 1
        } while fm.fileExists(atPath: "\(directory)/\(candidate)")

        return candidate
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
        if state == .completed { return 1.0 }
        guard task.fileSize > 0 else { return 0 }
        let downloaded = segments.reduce(0) { $0 + $1.bytesDownloaded }
        return min(Double(downloaded) / Double(task.fileSize), 1.0)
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
