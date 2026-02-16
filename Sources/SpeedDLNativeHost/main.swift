/// SpeedDL Native Messaging Host
/// Chrome launches this process to communicate with the SpeedDL app.
/// Protocol: Chrome sends/receives messages prefixed with a 4-byte length (little-endian).

import Foundation

struct NativeHost {
    static func run() {
        let stdinHandle = FileHandle.standardInput
        let stdoutHandle = FileHandle.standardOutput

        while true {
            // Read 4-byte message length (little-endian uint32)
            let lengthData = stdinHandle.readData(ofLength: 4)
            if lengthData.count < 4 { break }

            let length = lengthData.withUnsafeBytes { $0.load(as: UInt32.self) }
            if length == 0 || length > 1_048_576 { break } // Max 1 MB

            // Read the message body
            let messageData = stdinHandle.readData(ofLength: Int(length))
            if messageData.count < Int(length) { break }

            guard let json = try? JSONSerialization.jsonObject(with: messageData) as? [String: Any],
                  let messageType = json["type"] as? String
            else {
                sendResponse(["status": "error", "message": "Invalid JSON"], to: stdoutHandle)
                continue
            }

            switch messageType {
            case "newDownload":
                handleNewDownload(json, output: stdoutHandle)

            case "getStatus":
                handleGetStatus(output: stdoutHandle)

            case "activate":
                handleActivate(output: stdoutHandle)

            default:
                sendResponse(["status": "error", "message": "Unknown type: \(messageType)"], to: stdoutHandle)
            }
        }
    }

    static func handleNewDownload(_ message: [String: Any], output: FileHandle) {
        let url = message["url"] as? String ?? ""
        let fileName = message["fileName"] as? String ?? "download"
        let pageUrl = message["pageUrl"] as? String ?? ""
        let referrer = message["referrer"] as? String ?? ""
        let fileSize = message["fileSize"] as? Int ?? 0

        // Send to SpeedDL app via DistributedNotificationCenter
        let userInfo: [String: String] = [
            "url": url,
            "fileName": fileName,
            "pageUrl": pageUrl,
            "referrer": referrer,
            "fileSize": String(fileSize)
        ]

        DistributedNotificationCenter.default().post(
            name: NSNotification.Name("com.speeddl.newDownload"),
            object: nil,
            userInfo: userInfo
        )

        sendResponse(["status": "ok", "message": "Download sent to SpeedDL"], to: output)
    }

    static func handleGetStatus(output: FileHandle) {
        // Read status from shared UserDefaults
        let defaults = UserDefaults(suiteName: "com.speeddl.shared")
        let activeCount = defaults?.integer(forKey: "activeDownloadCount") ?? 0
        let totalSpeed = defaults?.string(forKey: "totalSpeedFormatted") ?? "0 B/s"

        var response: [String: Any] = [
            "status": "ok",
            "connected": true,
            "activeCount": activeCount,
            "totalSpeed": totalSpeed
        ]

        // Read active downloads info if available
        if let downloadsData = defaults?.data(forKey: "activeDownloadsJSON"),
           let downloads = try? JSONSerialization.jsonObject(with: downloadsData) as? [[String: Any]] {
            response["activeDownloads"] = downloads
        } else {
            response["activeDownloads"] = [] as [[String: Any]]
        }

        sendResponse(response, to: output)
    }

    static func handleActivate(output: FileHandle) {
        DistributedNotificationCenter.default().post(
            name: NSNotification.Name("com.speeddl.activate"),
            object: nil
        )
        sendResponse(["status": "ok"], to: output)
    }

    static func sendResponse(_ response: [String: Any], to output: FileHandle) {
        guard let data = try? JSONSerialization.data(withJSONObject: response) else { return }

        // Write 4-byte length prefix (little-endian)
        var length = UInt32(data.count)
        let lengthData = Data(bytes: &length, count: 4)

        output.write(lengthData)
        output.write(data)
    }
}

NativeHost.run()
