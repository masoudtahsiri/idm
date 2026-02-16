import Foundation

struct ProbeResult {
    let url: URL
    let fileSize: Int64
    let supportsRange: Bool
    let etag: String?
    let lastModified: String?
    let suggestedFileName: String?
    let contentType: String?
    let redirectedURL: URL?
    let singleConnectionSpeed: Double  // bytes/sec from speed test

    var fileName: String {
        if let suggested = suggestedFileName { return suggested }
        let effectiveURL = redirectedURL ?? url
        let lastComponent = effectiveURL.lastPathComponent
        if lastComponent.isEmpty || lastComponent == "/" {
            return "download"
        }
        return lastComponent.removingPercentEncoding ?? lastComponent
    }
}

actor HTTPProber {
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.httpShouldUsePipelining = true
        self.session = URLSession(configuration: config)
    }

    func probe(url: URL) async throws -> ProbeResult {
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.setValue("SpeedDL/1.0", forHTTPHeaderField: "User-Agent")

        let (_, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw ProbeError.invalidResponse
        }

        guard (200...399).contains(httpResponse.statusCode) else {
            throw ProbeError.httpError(httpResponse.statusCode)
        }

        let fileSize = httpResponse.expectedContentLength
        let acceptRanges = httpResponse.value(forHTTPHeaderField: "Accept-Ranges")
        let supportsRange = acceptRanges?.lowercased() == "bytes" || fileSize > 0
        let etag = httpResponse.value(forHTTPHeaderField: "ETag")
        let lastModified = httpResponse.value(forHTTPHeaderField: "Last-Modified")
        let contentType = httpResponse.value(forHTTPHeaderField: "Content-Type")

        let suggestedFileName = parseContentDisposition(
            httpResponse.value(forHTTPHeaderField: "Content-Disposition")
        )

        let redirectedURL: URL? = httpResponse.url != url ? httpResponse.url : nil

        // Speed test: download first 512KB to measure single-connection speed
        let effectiveURL = redirectedURL ?? url
        let speed = await measureSingleConnectionSpeed(url: effectiveURL, fileSize: fileSize)

        return ProbeResult(
            url: url,
            fileSize: fileSize,
            supportsRange: supportsRange,
            etag: etag,
            lastModified: lastModified,
            suggestedFileName: suggestedFileName,
            contentType: contentType,
            redirectedURL: redirectedURL,
            singleConnectionSpeed: speed
        )
    }

    func verifyRangeSupport(url: URL) async -> Bool {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        request.setValue("SpeedDL/1.0", forHTTPHeaderField: "User-Agent")

        do {
            let (_, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return false }
            return http.statusCode == 206
        } catch {
            return false
        }
    }

    /// Download a small chunk to measure how fast a single connection is
    private func measureSingleConnectionSpeed(url: URL, fileSize: Int64) async -> Double {
        let testSize: Int64 = 524_288 // 512KB
        guard fileSize > testSize else { return 0 }

        var request = URLRequest(url: url)
        request.setValue("bytes=0-\(testSize - 1)", forHTTPHeaderField: "Range")
        request.setValue("SpeedDL/1.0", forHTTPHeaderField: "User-Agent")

        let start = Date()
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else { return 0 }
            let elapsed = Date().timeIntervalSince(start)
            guard elapsed > 0 else { return 0 }
            return Double(data.count) / elapsed
        } catch {
            return 0
        }
    }

    private func parseContentDisposition(_ header: String?) -> String? {
        guard let header else { return nil }

        // Try filename*= (RFC 5987 encoding)
        if let range = header.range(of: "filename\\*=(?:UTF-8''|utf-8'')(.+)", options: .regularExpression) {
            let encoded = String(header[range]).components(separatedBy: "''").last ?? ""
            return encoded
                .removingPercentEncoding?
                .trimmingCharacters(in: .init(charactersIn: "\""))
        }

        // Try filename=
        if let range = header.range(of: "filename=\"?([^\";\n]+)\"?", options: .regularExpression) {
            return String(header[range])
                .replacingOccurrences(of: "filename=", with: "")
                .trimmingCharacters(in: .init(charactersIn: "\" "))
        }

        return nil
    }
}

enum ProbeError: LocalizedError {
    case invalidResponse
    case httpError(Int)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "Invalid server response"
        case .httpError(let code):
            return "HTTP error \(code)"
        }
    }
}
