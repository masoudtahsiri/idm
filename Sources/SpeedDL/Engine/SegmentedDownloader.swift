import Foundation

/// High-performance segmented downloader using URLSessionDataDelegate.
/// Each segment writes directly to its own FileHandle in the concurrent delegate queue.
final class SegmentedDownloader: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private var session: URLSession!
    private let bandwidthLimiter: BandwidthLimiter
    private let lock = NSLock()

    private var segments: [Int: LiveSegment] = [:]
    private var taskToSegment: [Int: Int] = [:]
    private var fileHandles: [Int: FileHandle] = [:]
    private var segmentSpeeds: [Int: SegmentSpeedInfo] = [:]
    private var isCancelled = false
    private var isPaused = false
    private var continuation: CheckedContinuation<Void, Error>?
    private var activeTaskCount = 0
    private var monitorTask: Task<Void, Never>?

    // Per-task speed limiting
    private var perTaskLimit: Int64 = 0 // bytes per second, 0 = unlimited
    private var intervalBytes: Int64 = 0
    private var intervalStart: Date = Date()
    private var isThrottled = false

    // Callbacks
    var onSegmentProgress: ((Int, Int64, Double) -> Void)?
    var onSegmentComplete: ((Int) -> Void)?
    var onSegmentFailed: ((Int, Error) -> Void)?
    var onTotalProgress: ((Int64) -> Void)?

    struct SegmentSpeedInfo {
        var bytesInInterval: Int64 = 0
        var lastCheck: Date = Date()
    }

    init(bandwidthLimiter: BandwidthLimiter) {
        self.bandwidthLimiter = bandwidthLimiter
        super.init()

        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 64
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 86400
        config.waitsForConnectivity = true
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpShouldUsePipelining = true

        self.session = URLSession(
            configuration: config,
            delegate: self,
            delegateQueue: nil // concurrent background queue
        )
    }

    func createSegments(
        fileSize: Int64,
        segmentCount: Int,
        taskId: UUID
    ) -> [LiveSegment] {
        let tempDir = FileAssembler.tempDirectory(for: taskId)
        let segmentSize = fileSize / Int64(segmentCount)
        var result: [LiveSegment] = []

        for i in 0..<segmentCount {
            let start = Int64(i) * segmentSize
            let end = (i == segmentCount - 1) ? (fileSize - 1) : (start + segmentSize - 1)
            let tempPath = "\(tempDir)/segment_\(i).tmp"

            let seg = LiveSegment(
                from: SegmentRecord(
                    index: i,
                    startByte: start,
                    endByte: end,
                    tempFilePath: tempPath
                )
            )
            result.append(seg)
        }
        return result
    }

    func download(
        url: URL,
        segments initialSegments: [LiveSegment],
        etag: String? = nil
    ) async throws {
        lock.lock()
        isCancelled = false
        isPaused = false
        activeTaskCount = 0

        for seg in initialSegments {
            segments[seg.index] = seg
        }
        lock.unlock()

        for seg in initialSegments where seg.state != .completed {
            startSegmentDownload(index: seg.index, url: url, etag: etag)
        }

        // Dynamic segmentation disabled — 32 initial segments is enough.
        // Adding connections mid-flight disrupts TCP congestion windows
        // and causes speed drops.

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            lock.lock()
            self.continuation = cont
            let allDone = segments.values.allSatisfy { $0.state == .completed }
            lock.unlock()

            if allDone {
                cont.resume()
            }
        }

        monitorTask?.cancel()
    }

    func pause() {
        lock.lock()
        isPaused = true
        lock.unlock()
        session.getAllTasks { tasks in
            tasks.forEach { $0.cancel() }
        }
        closeAllFileHandles()
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        lock.unlock()
        session.getAllTasks { tasks in
            tasks.forEach { $0.cancel() }
        }
        closeAllFileHandles()
    }

    func getSegments() -> [LiveSegment] {
        lock.lock()
        defer { lock.unlock() }
        return Array(segments.values).sorted { $0.index < $1.index }
    }

    func setSpeedLimit(_ bytesPerSecond: Int64) {
        lock.lock()
        perTaskLimit = bytesPerSecond
        // If removing limit, resume any throttled tasks
        if bytesPerSecond <= 0 && isThrottled {
            isThrottled = false
            lock.unlock()
            session.getAllTasks { tasks in
                tasks.forEach { $0.resume() }
            }
        } else {
            lock.unlock()
        }
    }

    // MARK: - Start a single segment download

    private func startSegmentDownload(index: Int, url: URL, etag: String?) {
        lock.lock()
        guard var segment = segments[index], !isCancelled, !isPaused else {
            lock.unlock()
            return
        }

        segment.state = .downloading
        segments[index] = segment
        lock.unlock()

        let fm = FileManager.default
        let tempPath = segment.tempFilePath
        let dir = (tempPath as NSString).deletingLastPathComponent
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)

        if !fm.fileExists(atPath: tempPath) {
            fm.createFile(atPath: tempPath, contents: nil)
        }

        guard let fh = FileHandle(forWritingAtPath: tempPath) else { return }
        fh.seekToEndOfFile()

        lock.lock()
        fileHandles[index] = fh
        segmentSpeeds[index] = SegmentSpeedInfo()
        lock.unlock()

        var request = URLRequest(url: url)
        let rangeStart = segment.currentOffset
        let rangeEnd = segment.endByte
        request.setValue("bytes=\(rangeStart)-\(rangeEnd)", forHTTPHeaderField: "Range")
        request.setValue("SpeedDL/1.0 (macOS)", forHTTPHeaderField: "User-Agent")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue("keep-alive", forHTTPHeaderField: "Connection")

        if let etag {
            request.setValue(etag, forHTTPHeaderField: "If-Range")
        }

        let dataTask = session.dataTask(with: request)

        lock.lock()
        taskToSegment[dataTask.taskIdentifier] = index
        activeTaskCount += 1
        lock.unlock()

        dataTask.resume()
    }

    // MARK: - URLSessionDataDelegate

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        guard let index = taskToSegment[dataTask.taskIdentifier],
              var segment = segments[index],
              !isCancelled, !isPaused else {
            lock.unlock()
            return
        }

        let fh = fileHandles[index]
        let chunkSize = Int64(data.count)
        segment.bytesDownloaded += chunkSize
        segments[index] = segment

        // Per-task speed limiting
        intervalBytes += chunkSize
        let limit = perTaskLimit

        // Speed tracking
        var speedInfo = segmentSpeeds[index] ?? SegmentSpeedInfo()
        speedInfo.bytesInInterval += chunkSize
        let now = Date()
        let elapsed = now.timeIntervalSince(speedInfo.lastCheck)

        if elapsed >= 0.5 {
            let speed = Double(speedInfo.bytesInInterval) / elapsed
            segment.speed = speed
            segments[index] = segment
            speedInfo.bytesInInterval = 0
            speedInfo.lastCheck = now
            segmentSpeeds[index] = speedInfo

            let totalDL = totalDownloadedLocked()
            lock.unlock()

            fh?.write(data)

            onSegmentProgress?(index, segment.bytesDownloaded, speed)
            onTotalProgress?(totalDL)
        } else {
            segmentSpeeds[index] = speedInfo
            lock.unlock()

            fh?.write(data)
        }

        // Throttle: if we've exceeded the per-task limit for this interval, suspend all tasks
        if limit > 0 {
            lock.lock()
            let intervalElapsed = now.timeIntervalSince(intervalStart)
            if intervalElapsed >= 1.0 {
                // Reset interval
                intervalBytes = 0
                intervalStart = now
                if isThrottled {
                    isThrottled = false
                    lock.unlock()
                    session.getAllTasks { tasks in
                        tasks.forEach { $0.resume() }
                    }
                } else {
                    lock.unlock()
                }
            } else if intervalBytes >= limit && !isThrottled {
                isThrottled = true
                let sleepTime = max(1.0 - intervalElapsed, 0.05)
                lock.unlock()
                // Suspend all data tasks until next interval
                session.getAllTasks { [weak self] tasks in
                    tasks.forEach { $0.suspend() }
                    DispatchQueue.global().asyncAfter(deadline: .now() + sleepTime) { [weak self] in
                        guard let self else { return }
                        self.lock.lock()
                        self.intervalBytes = 0
                        self.intervalStart = Date()
                        self.isThrottled = false
                        let paused = self.isPaused
                        let cancelled = self.isCancelled
                        self.lock.unlock()
                        if !paused && !cancelled {
                            self.session.getAllTasks { tasks in
                                tasks.forEach { $0.resume() }
                            }
                        }
                    }
                }
            } else {
                lock.unlock()
            }
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        guard let index = taskToSegment[task.taskIdentifier] else {
            lock.unlock()
            return
        }

        fileHandles[index]?.closeFile()
        fileHandles.removeValue(forKey: index)
        taskToSegment.removeValue(forKey: task.taskIdentifier)
        activeTaskCount -= 1

        if let error, !isCancelled, !isPaused {
            if var segment = segments[index] {
                segment.state = .failed
                segment.speed = 0
                segments[index] = segment
            }
            lock.unlock()
            onSegmentFailed?(index, error)
        } else if !isCancelled && !isPaused {
            if var segment = segments[index] {
                segment.state = .completed
                segment.speed = 0
                segments[index] = segment
            }

            let allDone = segments.values.allSatisfy { $0.state == .completed || $0.state == .failed }
            let cont = self.continuation
            if allDone {
                self.continuation = nil
            }
            lock.unlock()

            onSegmentComplete?(index)
            onTotalProgress?(totalDownloaded())

            if allDone {
                cont?.resume()
            }
        } else {
            // Paused or cancelled — resume continuation when all URL tasks are done
            let allTasksDone = activeTaskCount <= 0
            let cont = allTasksDone ? self.continuation : nil
            if allTasksDone { self.continuation = nil }
            lock.unlock()

            if let cont {
                cont.resume(throwing: CancellationError())
            }
        }
    }

    // MARK: - Dynamic Segmentation Monitor

    private func monitorAndRebalance(url: URL, etag: String?) async {
        var nextIndex: Int = {
            lock.lock()
            defer { lock.unlock() }
            return segments.count
        }()

        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { break }

            lock.lock()
            guard !isCancelled, !isPaused else {
                lock.unlock()
                break
            }

            let allSegments = Array(segments.values)
            let activeCount = allSegments.filter { $0.state == .downloading }.count
            let allDone = allSegments.allSatisfy { $0.state == .completed || $0.state == .failed }

            if allDone {
                lock.unlock()
                break
            }

            guard let largest = allSegments
                .filter({ $0.state == .downloading && $0.remainingBytes > 1_048_576 })
                .max(by: { $0.remainingBytes < $1.remainingBytes })
            else {
                lock.unlock()
                continue
            }

            if segments.count >= 64 || activeCount >= 48 {
                lock.unlock()
                continue
            }

            let splitPoint = largest.currentOffset + largest.remainingBytes / 2
            let tempDir = (largest.tempFilePath as NSString).deletingLastPathComponent
            let newIndex = nextIndex
            nextIndex += 1

            let newSegment = LiveSegment(
                from: SegmentRecord(
                    index: newIndex,
                    startByte: splitPoint,
                    endByte: largest.endByte,
                    tempFilePath: "\(tempDir)/segment_\(newIndex).tmp"
                )
            )
            segments[newIndex] = newSegment
            lock.unlock()

            startSegmentDownload(index: newIndex, url: url, etag: etag)
        }
    }

    // MARK: - Helpers

    private func totalDownloaded() -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        return segments.values.reduce(0) { $0 + $1.bytesDownloaded }
    }

    private func totalDownloadedLocked() -> Int64 {
        segments.values.reduce(0) { $0 + $1.bytesDownloaded }
    }

    private func closeAllFileHandles() {
        lock.lock()
        for (_, fh) in fileHandles {
            fh.closeFile()
        }
        fileHandles.removeAll()
        lock.unlock()
    }
}

enum SegmentError: LocalizedError {
    case cannotOpenFile(String)
    case badResponse

    var errorDescription: String? {
        switch self {
        case .cannotOpenFile(let path): return "Cannot open temp file: \(path)"
        case .badResponse: return "Bad server response for segment"
        }
    }
}
