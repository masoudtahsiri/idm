import SwiftUI
import SwiftData
import AppKit

class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

@main
struct SpeedDLApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    let container: ModelContainer

    @State private var downloadEngine = DownloadEngine()

    init() {
        do {
            let schema = Schema([DownloadTask.self, SegmentRecord.self])
            let config = ModelConfiguration("SpeedDL", isStoredInMemoryOnly: false)
            container = try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Failed to create ModelContainer: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            MainWindow()
                .environment(downloadEngine)
                .frame(minWidth: 800, minHeight: 500)
        }
        .modelContainer(container)
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: true))
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Download") {
                    NotificationCenter.default.post(name: .showAddDownload, object: nil)
                }
                .keyboardShortcut("n", modifiers: .command)
            }
        }

        WindowGroup("Download", for: UUID.self) { $taskId in
            if let taskId {
                DownloadDetailView(taskId: taskId)
                    .environment(downloadEngine)
            }
        }
        .modelContainer(container)
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: true))
        .defaultSize(width: 520, height: 440)

        MenuBarExtra("SpeedDL", systemImage: "arrow.down.circle.fill") {
            MenuBarView()
                .environment(downloadEngine)
                .modelContainer(container)
        }

        Settings {
            SettingsView()
                .environment(downloadEngine)
                .modelContainer(container)
        }
    }
}

extension Notification.Name {
    static let showAddDownload = Notification.Name("showAddDownload")
    static let addDownloadURL = Notification.Name("addDownloadURL")
    static let downloadCompleted = Notification.Name("downloadCompleted")
}
