import Foundation
import SafariServices

/// Handles messages from the Safari Web Extension's JavaScript code.
/// This is the bridge between the browser extension and the native macOS app.
class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let request = context.inputItems.first as? NSExtensionItem

        let message = request?.userInfo?[SFExtensionMessageKey] as? [String: Any] ?? [:]
        let messageType = message["type"] as? String ?? ""

        switch messageType {
        case "newDownload":
            handleNewDownload(message: message, context: context)

        case "getStatus":
            handleGetStatus(context: context)

        case "activate":
            handleActivate(context: context)

        default:
            sendResponse(["status": "unknown_message"], context: context)
        }
    }

    private func handleNewDownload(message: [String: Any], context: NSExtensionContext) {
        guard let url = message["url"] as? String else {
            sendResponse(["status": "error", "message": "No URL provided"], context: context)
            return
        }

        let fileName = message["fileName"] as? String ?? "download"

        // Post notification to the main app to add this download
        let userInfo: [String: Any] = [
            "url": url,
            "fileName": fileName,
            "pageUrl": message["pageUrl"] as? String ?? "",
            "pageTitle": message["pageTitle"] as? String ?? ""
        ]

        DistributedNotificationCenter.default().post(
            name: NSNotification.Name("com.speeddl.newDownload"),
            object: nil,
            userInfo: userInfo
        )

        sendResponse(["status": "ok", "message": "Download queued"], context: context)
    }

    private func handleGetStatus(context: NSExtensionContext) {
        // The main app could write status to a shared UserDefaults suite
        let defaults = UserDefaults(suiteName: "group.com.speeddl.shared")
        let activeCount = defaults?.integer(forKey: "activeDownloadCount") ?? 0
        let totalSpeed = defaults?.double(forKey: "totalSpeed") ?? 0

        sendResponse([
            "status": "connected",
            "activeCount": activeCount,
            "totalSpeed": totalSpeed
        ], context: context)
    }

    private func handleActivate(context: NSExtensionContext) {
        DistributedNotificationCenter.default().post(
            name: NSNotification.Name("com.speeddl.activate"),
            object: nil
        )
        sendResponse(["status": "ok"], context: context)
    }

    private func sendResponse(_ response: [String: Any], context: NSExtensionContext) {
        let item = NSExtensionItem()
        item.userInfo = [SFExtensionMessageKey: response]
        context.completeRequest(returningItems: [item])
    }
}
