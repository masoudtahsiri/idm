import SwiftUI
import SwiftData

struct MenuBarView: View {
    @Environment(DownloadEngine.self) private var engine
    @Query(
        filter: #Predicate<DownloadTask> { $0.stateRaw == "downloading" || $0.stateRaw == "probing" },
        sort: \DownloadTask.dateAdded, order: .reverse
    ) private var activeDownloads: [DownloadTask]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Header
            HStack {
                Text("SpeedDL")
                    .font(.headline)
                Spacer()
                Text(FormatUtils.speed(engine.totalSpeed))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.blue)
            }
            .padding(.horizontal, 8)
            .padding(.top, 4)

            Divider()

            if activeDownloads.isEmpty {
                Text("No active downloads")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
            } else {
                ForEach(activeDownloads.prefix(5)) { task in
                    menuBarRow(task)
                }
            }

            Divider()

            Button("New Download...") {
                NotificationCenter.default.post(name: .showAddDownload, object: nil)
                NSApplication.shared.activate(ignoringOtherApps: true)
            }
            .keyboardShortcut("n")

            if !activeDownloads.isEmpty {
                Button("Pause All") {
                    for task in activeDownloads {
                        Task { await engine.pauseDownload(taskId: task.id) }
                    }
                }
            }

            Divider()

            Button("Open SpeedDL") {
                NSApplication.shared.activate(ignoringOtherApps: true)
            }

            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .padding(4)
        .frame(width: 280)
    }

    private func menuBarRow(_ task: DownloadTask) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(task.fileName)
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if let active = engine.activeDownloads[task.id] {
                    Text(FormatUtils.speed(active.speedTracker.currentSpeed))
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.blue)
                }
            }

            if let active = engine.activeDownloads[task.id] {
                ProgressView(value: active.progress)
                    .tint(.blue)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
    }
}
