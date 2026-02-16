import Foundation

@Observable
final class SpeedTracker: @unchecked Sendable {
    private(set) var currentSpeed: Double = 0
    private(set) var averageSpeed: Double = 0
    private(set) var estimatedTimeRemaining: TimeInterval = 0
    private(set) var speedHistory: [Double] = []

    private var lastUpdateTime: Date?
    private var lastTotalBytes: Int64 = 0
    private var startTime: Date?
    private var sampleCount = 0
    private let lock = NSLock()
    private let maxHistorySize = 120

    /// EMA smoothing: lower = smoother
    private let alpha: Double = 0.08

    /// Update display every 1 second for stability
    private let updateInterval: TimeInterval = 1.0

    /// Skip first N samples to let TCP connections settle
    private let warmupSamples = 3

    func start(initialBytes: Int64 = 0) {
        lock.lock()
        defer { lock.unlock() }
        lastTotalBytes = initialBytes
        startTime = Date()
        lastUpdateTime = nil
        sampleCount = 0
        speedHistory = []
        currentSpeed = 0
        averageSpeed = 0
        estimatedTimeRemaining = 0
    }

    func update(totalBytes: Int64, remaining: Int64) {
        lock.lock()
        defer { lock.unlock() }

        let now = Date()

        // Throttle: only update every 1 second
        if let last = lastUpdateTime, now.timeIntervalSince(last) < updateInterval {
            return
        }

        if let lastTime = lastUpdateTime {
            let dt = now.timeIntervalSince(lastTime)
            if dt > 0 {
                let instantaneous = Double(totalBytes - lastTotalBytes) / dt
                sampleCount += 1

                if sampleCount <= warmupSamples {
                    // During warmup, just collect — don't display yet
                    // Use the latest sample as starting point
                    currentSpeed = instantaneous
                    averageSpeed = instantaneous
                } else {
                    // Steady state: smooth EMA
                    currentSpeed = alpha * instantaneous + (1 - alpha) * currentSpeed
                    averageSpeed = currentSpeed
                }
            }
        }

        lastUpdateTime = now
        lastTotalBytes = totalBytes

        // ETA
        if averageSpeed > 100 && sampleCount > warmupSamples {
            estimatedTimeRemaining = Double(remaining) / averageSpeed
        } else {
            estimatedTimeRemaining = 0
        }

        // History for graph
        if sampleCount > warmupSamples {
            speedHistory.append(currentSpeed)
            if speedHistory.count > maxHistorySize {
                speedHistory.removeFirst()
            }
        }
    }

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        lastUpdateTime = nil
        lastTotalBytes = 0
        sampleCount = 0
        speedHistory = []
        currentSpeed = 0
        averageSpeed = 0
        estimatedTimeRemaining = 0
        startTime = nil
    }
}
