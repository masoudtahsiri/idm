import Foundation

actor BandwidthLimiter {
    private var tokensAvailable: Double
    private var maxTokens: Double
    private var refillRate: Double // bytes per second
    private var lastRefill: Date
    private var isEnabled: Bool

    init(bytesPerSecond: Int64 = 0) {
        let limit = Double(bytesPerSecond)
        self.isEnabled = bytesPerSecond > 0
        self.maxTokens = max(limit, 65536)
        self.tokensAvailable = self.maxTokens
        self.refillRate = limit
        self.lastRefill = Date()
    }

    func setLimit(bytesPerSecond: Int64) {
        if bytesPerSecond <= 0 {
            isEnabled = false
            return
        }
        isEnabled = true
        refillRate = Double(bytesPerSecond)
        maxTokens = max(refillRate, 65536)
        tokensAvailable = min(tokensAvailable, maxTokens)
    }

    /// Returns the number of bytes allowed to read right now.
    /// May return a smaller amount than requested — caller should only read that many bytes.
    func requestTokens(_ requested: Int) async -> Int {
        guard isEnabled else { return requested }

        refillTokens()

        if tokensAvailable >= Double(requested) {
            tokensAvailable -= Double(requested)
            return requested
        }

        if tokensAvailable > 0 {
            let allowed = Int(tokensAvailable)
            tokensAvailable = 0
            return max(allowed, 1)
        }

        // No tokens available — wait for refill
        let waitTime = Double(requested) / refillRate
        try? await Task.sleep(nanoseconds: UInt64(min(waitTime, 0.1) * 1_000_000_000))
        refillTokens()

        let allowed = min(Double(requested), tokensAvailable)
        tokensAvailable -= allowed
        return max(Int(allowed), 1)
    }

    private func refillTokens() {
        let now = Date()
        let elapsed = now.timeIntervalSince(lastRefill)
        lastRefill = now
        tokensAvailable = min(tokensAvailable + elapsed * refillRate, maxTokens)
    }
}
