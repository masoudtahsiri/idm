import Foundation

struct FileAssembler {
    enum AssemblyError: LocalizedError {
        case segmentFileMissing(Int)
        case sizeMismatch(expected: Int64, actual: Int64)
        case writeFailed(String)

        var errorDescription: String? {
            switch self {
            case .segmentFileMissing(let idx):
                return "Segment \(idx) temp file is missing"
            case .sizeMismatch(let expected, let actual):
                return "File size mismatch: expected \(expected), got \(actual)"
            case .writeFailed(let msg):
                return "Write failed: \(msg)"
            }
        }
    }

    static func assemble(
        segments: [LiveSegment],
        to destinationPath: String,
        expectedSize: Int64
    ) throws {
        let fm = FileManager.default
        let destURL = URL(fileURLWithPath: destinationPath)
        let destDir = destURL.deletingLastPathComponent().path

        // Ensure destination directory exists
        if !fm.fileExists(atPath: destDir) {
            try fm.createDirectory(atPath: destDir, withIntermediateDirectories: true)
        }

        // Remove existing file at destination
        if fm.fileExists(atPath: destinationPath) {
            try fm.removeItem(atPath: destinationPath)
        }

        // Create the destination file
        fm.createFile(atPath: destinationPath, contents: nil)
        guard let writeHandle = FileHandle(forWritingAtPath: destinationPath) else {
            throw AssemblyError.writeFailed("Cannot open destination for writing")
        }
        defer { writeHandle.closeFile() }

        let sorted = segments.sorted { $0.index < $1.index }
        let bufferSize = 4 * 1024 * 1024 // 4 MB buffer

        for segment in sorted {
            guard fm.fileExists(atPath: segment.tempFilePath) else {
                throw AssemblyError.segmentFileMissing(segment.index)
            }

            guard let readHandle = FileHandle(forReadingAtPath: segment.tempFilePath) else {
                throw AssemblyError.segmentFileMissing(segment.index)
            }
            defer { readHandle.closeFile() }

            while true {
                let data = readHandle.readData(ofLength: bufferSize)
                if data.isEmpty { break }
                writeHandle.write(data)
            }
        }

        // Verify file size
        if expectedSize > 0 {
            let attrs = try fm.attributesOfItem(atPath: destinationPath)
            let actualSize = (attrs[.size] as? Int64) ?? 0
            if actualSize != expectedSize {
                throw AssemblyError.sizeMismatch(expected: expectedSize, actual: actualSize)
            }
        }
    }

    static func cleanupTempFiles(segments: [LiveSegment]) {
        let fm = FileManager.default
        for segment in segments {
            try? fm.removeItem(atPath: segment.tempFilePath)
        }
    }

    static func tempDirectory(for taskId: UUID) -> String {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let tempDir = appSupport
            .appendingPathComponent("SpeedDL", isDirectory: true)
            .appendingPathComponent("temp", isDirectory: true)
            .appendingPathComponent(taskId.uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        return tempDir.path
    }
}
