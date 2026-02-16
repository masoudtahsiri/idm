import Foundation
import SwiftData

@Observable
final class DownloadQueue: @unchecked Sendable {
    private let engine: DownloadEngine
    private var monitorTask: Task<Void, Never>?

    var isPausedAll = false

    init(engine: DownloadEngine) {
        self.engine = engine
    }

    func startMonitoring(modelContext: ModelContext) {
        monitorTask?.cancel()
        monitorTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.processQueue(modelContext: modelContext)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    func stopMonitoring() {
        monitorTask?.cancel()
        monitorTask = nil
    }

    func addDownload(
        url: String,
        fileName: String,
        savePath: String,
        modelContext: ModelContext
    ) async throws -> DownloadTask {
        guard let parsedURL = URL(string: url) else {
            throw QueueError.invalidURL
        }

        let task = DownloadTask(
            url: url,
            fileName: fileName,
            savePath: savePath
        )

        // Probe to get file info
        do {
            let probe = try await engine.probe(url: parsedURL)
            task.fileSize = probe.fileSize
            task.supportsRange = probe.supportsRange
            task.etag = probe.etag
            task.lastModified = probe.lastModified
            if fileName.isEmpty || fileName == "download" {
                task.fileName = probe.fileName
            }
            task.category = DownloadCategory.categorize(filename: task.fileName)
            task.segmentCount = AppSettings.segmentCount(forFileSize: probe.fileSize, singleConnectionSpeed: probe.singleConnectionSpeed)
        } catch {
            // Still add the task, will probe again on start
        }

        modelContext.insert(task)
        try modelContext.save()

        return task
    }

    func startTask(_ task: DownloadTask, modelContext: ModelContext) {
        guard !isPausedAll else { return }
        engine.startDownload(task: task, modelContext: modelContext)
    }

    func pauseTask(_ task: DownloadTask) async {
        await engine.pauseDownload(taskId: task.id)
        task.state = .paused
    }

    func resumeTask(_ task: DownloadTask, modelContext: ModelContext) {
        guard !isPausedAll else {
            task.state = .queued
            return
        }
        task.state = .queued
        engine.resumeDownload(task: task, modelContext: modelContext)
    }

    func cancelTask(_ task: DownloadTask, modelContext: ModelContext) async {
        await engine.cancelDownload(taskId: task.id)
        modelContext.delete(task)
        try? modelContext.save()
    }

    func retryTask(_ task: DownloadTask, modelContext: ModelContext) {
        task.state = .queued
        task.errorMessage = nil
        startTask(task, modelContext: modelContext)
    }

    func pauseAll(modelContext: ModelContext) async {
        isPausedAll = true
        let activeTasks = engine.activeDownloads.keys
        for taskId in activeTasks {
            await engine.pauseDownload(taskId: taskId)
        }
    }

    func resumeAll(modelContext: ModelContext) {
        isPausedAll = false
        // Queue processing will pick up queued tasks
    }

    // MARK: - Queue Processing

    private func processQueue(modelContext: ModelContext) async {
        guard !isPausedAll else { return }

        let maxConcurrent = AppSettings.shared.maxConcurrentDownloads
        let currentActive = engine.activeCount

        if currentActive >= maxConcurrent { return }

        let slotsAvailable = maxConcurrent - currentActive

        // Fetch queued tasks ordered by priority (high first) then date
        let descriptor = FetchDescriptor<DownloadTask>(
            predicate: #Predicate { $0.stateRaw == "queued" },
            sortBy: [
                SortDescriptor(\DownloadTask.priorityRaw, order: .reverse),
                SortDescriptor(\DownloadTask.dateAdded, order: .forward)
            ]
        )

        guard let queuedTasks = try? modelContext.fetch(descriptor) else { return }

        for task in queuedTasks.prefix(slotsAvailable) {
            // Check scheduled time
            if let scheduled = task.scheduledDate, scheduled > Date() {
                continue
            }
            engine.startDownload(task: task, modelContext: modelContext)
        }
    }
}

enum QueueError: LocalizedError {
    case invalidURL

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid download URL"
        }
    }
}
