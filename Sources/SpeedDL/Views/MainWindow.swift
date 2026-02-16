import SwiftUI
import SwiftData

// MARK: - Sidebar Filter

enum SidebarFilter: String, CaseIterable, Identifiable {
    case all = "All Downloads"
    case compressed = "Compressed"
    case documents = "Documents"
    case music = "Music"
    case programs = "Programs"
    case video = "Video"
    case images = "Images"
    case unfinished = "Unfinished"
    case finished = "Finished"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .all: return "arrow.down.circle.fill"
        case .compressed: return "archivebox.fill"
        case .documents: return "doc.fill"
        case .music: return "music.note"
        case .programs: return "app.fill"
        case .video: return "film.fill"
        case .images: return "photo.fill"
        case .unfinished: return "arrow.down.to.line"
        case .finished: return "checkmark.circle.fill"
        }
    }

    var iconColor: Color {
        switch self {
        case .all: return .blue
        case .compressed: return .orange
        case .documents: return .blue
        case .music: return .pink
        case .programs: return .green
        case .video: return .purple
        case .images: return .teal
        case .unfinished: return .orange
        case .finished: return .green
        }
    }

    /// Category-based filters
    static var categories: [SidebarFilter] {
        [.compressed, .documents, .music, .programs, .video, .images]
    }

    /// Status-based filters
    static var statuses: [SidebarFilter] {
        [.unfinished, .finished]
    }

    func matches(_ task: DownloadTask) -> Bool {
        switch self {
        case .all: return true
        case .compressed: return task.category == .archives
        case .documents: return task.category == .documents
        case .music: return task.category == .music
        case .programs: return task.category == .apps
        case .video: return task.category == .videos
        case .images: return task.category == .images
        case .unfinished: return task.state != .completed
        case .finished: return task.state == .completed
        }
    }
}

// MARK: - Main Window

struct MainWindow: View {
    @Environment(DownloadEngine.self) private var engine
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openWindow) private var openWindow
    @Query(sort: \DownloadTask.dateAdded, order: .reverse) private var downloads: [DownloadTask]

    @State private var showAddSheet = false
    @State private var selectedFilter: SidebarFilter = .all
    @State private var selectedTaskIDs: Set<UUID> = []
    @State private var searchText = ""

    private var filteredDownloads: [DownloadTask] {
        downloads.filter { task in
            let matchesFilter = selectedFilter.matches(task)
            let matchesSearch = searchText.isEmpty ||
                task.fileName.localizedCaseInsensitiveContains(searchText) ||
                task.url.localizedCaseInsensitiveContains(searchText)
            return matchesFilter && matchesSearch
        }
    }

    private var selectedTask: DownloadTask? {
        guard let id = selectedTaskIDs.first else { return nil }
        return downloads.first { $0.id == id }
    }

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            downloadTable
        }
        .searchable(text: $searchText, prompt: "Search downloads...")
        .toolbar { toolbarContent }
        .sheet(isPresented: $showAddSheet) {
            AddDownloadSheet()
        }
        .onReceive(NotificationCenter.default.publisher(for: .showAddDownload)) { _ in
            showAddSheet = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .addDownloadURL)) { notification in
            if notification.object is URL {
                showAddSheet = true
            }
        }
        .onDeleteCommand {
            deleteSelectedTasks()
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List(selection: $selectedFilter) {
            Section("Categories") {
                ForEach([SidebarFilter.all] + SidebarFilter.categories) { filter in
                    sidebarRow(filter, count: downloads.filter { filter.matches($0) }.count)
                        .tag(filter)
                }
            }

            Section("Status") {
                ForEach(SidebarFilter.statuses) { filter in
                    sidebarRow(filter, count: downloads.filter { filter.matches($0) }.count)
                        .tag(filter)
                }
            }
        }
        .listStyle(.sidebar)
        .frame(minWidth: 180)
    }

    private func sidebarRow(_ filter: SidebarFilter, count: Int) -> some View {
        Label {
            HStack {
                Text(filter.rawValue)
                Spacer()
                if count > 0 {
                    Text("\(count)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(.quaternary, in: Capsule())
                }
            }
        } icon: {
            Image(systemName: filter.icon)
                .foregroundStyle(filter.iconColor)
        }
    }

    // MARK: - Download Table

    private var downloadTable: some View {
        VStack(spacing: 0) {
            if filteredDownloads.isEmpty {
                Spacer()
                VStack(spacing: 12) {
                    Image(systemName: "arrow.down.circle.dotted")
                        .font(.system(size: 48))
                        .foregroundStyle(.tertiary)
                    Text("No Downloads")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text("Press \u{2318}N or click + to add a download")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
            } else {
                Table(filteredDownloads, selection: $selectedTaskIDs) {
                    TableColumn("File Name") { task in
                        fileNameCell(task)
                    }
                    .width(min: 180, ideal: 260)

                    TableColumn("Size") { task in
                        Text(task.fileSize > 0 ? FormatUtils.fileSize(task.fileSize) : "--")
                            .monospacedDigit()
                            .font(.caption)
                    }
                    .width(min: 60, ideal: 80)

                    TableColumn("Status") { task in
                        statusCell(task)
                    }
                    .width(min: 70, ideal: 90)

                    TableColumn("Time Left") { task in
                        timeLeftCell(task)
                            .font(.caption)
                            .monospacedDigit()
                    }
                    .width(min: 60, ideal: 80)

                    TableColumn("Transfer Rate") { task in
                        transferRateCell(task)
                            .font(.caption)
                            .monospacedDigit()
                    }
                    .width(min: 70, ideal: 90)

                    TableColumn("Date Added") { task in
                        Text(task.dateAdded, style: .date)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 70, ideal: 90)
                }
                .tableStyle(.inset(alternatesRowBackgrounds: true))
                .contextMenu(forSelectionType: UUID.self) { ids in
                    if let id = ids.first, let task = downloads.first(where: { $0.id == id }) {
                        contextMenu(for: task)
                    }
                } primaryAction: { ids in
                    // Double-click opens detail window
                    if let id = ids.first {
                        openWindow(value: id)
                    }
                }
            }

            // Status bar
            Divider()
            HStack(spacing: 12) {
                Text("\(downloads.count) downloads")
                    .foregroundStyle(.tertiary)

                if engine.activeCount > 0 {
                    Text("\(engine.activeCount) active")
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if engine.totalSpeed > 0 {
                    Image(systemName: "arrow.down")
                        .foregroundStyle(.blue)
                    Text(FormatUtils.speed(engine.totalSpeed))
                        .foregroundStyle(.blue)
                        .fontWeight(.medium)
                        .monospacedDigit()
                }
            }
            .font(.caption)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
    }

    // MARK: - Table Cells

    private func fileNameCell(_ task: DownloadTask) -> some View {
        HStack(spacing: 8) {
            fileIcon(task)
                .frame(width: 20, height: 20)
            Text(task.fileName)
                .lineLimit(1)
                .truncationMode(.middle)
                .font(.caption)
        }
    }

    private func fileIcon(_ task: DownloadTask) -> some View {
        let (icon, color): (String, Color) = {
            switch task.category {
            case .documents: return ("doc.fill", Color.blue)
            case .videos: return ("film.fill", Color.purple)
            case .music: return ("music.note", Color.pink)
            case .apps: return ("app.fill", Color.green)
            case .archives: return ("archivebox.fill", Color.orange)
            case .images: return ("photo.fill", Color.teal)
            case .other: return ("doc.fill", Color.gray)
            }
        }()
        return Image(systemName: icon)
            .font(.caption)
            .foregroundStyle(color)
    }

    private func statusCell(_ task: DownloadTask) -> some View {
        let active = engine.activeDownloads[task.id]
        let progressValue = active?.progress ?? task.progress
        let state = active?.state ?? task.state

        return HStack(spacing: 4) {
            switch state {
            case .downloading:
                Text("\(Int(progressValue * 100))%")
                    .foregroundStyle(.blue)
            case .paused:
                Text("Paused")
                    .foregroundStyle(.orange)
            case .completed:
                Text("Complete")
                    .foregroundStyle(.green)
            case .failed:
                Text("Error")
                    .foregroundStyle(.red)
            case .queued:
                Text("Queued")
                    .foregroundStyle(.secondary)
            case .probing:
                Text("Connecting")
                    .foregroundStyle(.orange)
            case .merging:
                Text("Merging")
                    .foregroundStyle(.purple)
            case .scheduled:
                Text("Scheduled")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
    }

    private func timeLeftCell(_ task: DownloadTask) -> some View {
        let active = engine.activeDownloads[task.id]
        if let active, active.state == .downloading {
            let eta = active.speedTracker.estimatedTimeRemaining
            return Text(eta > 0 ? FormatUtils.timeRemaining(eta) : "...")
                .foregroundStyle(.secondary)
        } else {
            return Text("")
                .foregroundStyle(.secondary)
        }
    }

    private func transferRateCell(_ task: DownloadTask) -> some View {
        let active = engine.activeDownloads[task.id]
        if let active, active.state == .downloading {
            return Text(FormatUtils.speed(active.speedTracker.averageSpeed))
                .foregroundStyle(.blue)
                .fontWeight(.medium)
        } else {
            return Text("")
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                showAddSheet = true
            } label: {
                Label("Add", systemImage: "plus")
            }
            .keyboardShortcut("n", modifiers: .command)
        }

        ToolbarItemGroup(placement: .automatic) {
            if let task = selectedTask {
                if task.isActive {
                    Button {
                        Task { await engine.pauseDownload(taskId: task.id) }
                        task.state = .paused
                    } label: {
                        Label("Pause", systemImage: "pause.fill")
                    }
                } else if task.state == .paused || task.state == .queued || task.state == .failed {
                    Button {
                        engine.resumeDownload(task: task, modelContext: modelContext)
                    } label: {
                        Label("Resume", systemImage: "play.fill")
                    }
                }

                if task.state != .completed {
                    Button {
                        openWindow(value: task.id)
                    } label: {
                        Label("Info", systemImage: "info.circle")
                    }
                }

                Button {
                    deleteSelectedTasks()
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }

    // MARK: - Context Menu

    @ViewBuilder
    private func contextMenu(for task: DownloadTask) -> some View {
        if task.isActive {
            Button("Pause") {
                Task { await engine.pauseDownload(taskId: task.id) }
                task.state = .paused
            }
        }
        if task.state == .paused || task.state == .queued || task.state == .failed {
            Button("Resume") { engine.resumeDownload(task: task, modelContext: modelContext) }
        }
        if task.state == .completed {
            Button("Open") {
                let path = "\(task.savePath)/\(task.fileName)"
                NSWorkspace.shared.open(URL(fileURLWithPath: path))
            }
            Button("Show in Finder") {
                let path = "\(task.savePath)/\(task.fileName)"
                NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: task.savePath)
            }
        }

        Divider()

        if task.state != .completed {
            Button("Info") {
                openWindow(value: task.id)
            }
        }

        Button("Copy URL") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(task.url, forType: .string)
        }

        Divider()

        Button("Delete", role: .destructive) {
            Task { await engine.cancelDownload(taskId: task.id) }
            modelContext.delete(task)
            try? modelContext.save()
            selectedTaskIDs.remove(task.id)
        }
    }

    // MARK: - Helpers

    private func deleteSelectedTasks() {
        for id in selectedTaskIDs {
            if let task = downloads.first(where: { $0.id == id }) {
                Task { await engine.cancelDownload(taskId: task.id) }
                modelContext.delete(task)
            }
        }
        try? modelContext.save()
        selectedTaskIDs.removeAll()
    }
}
