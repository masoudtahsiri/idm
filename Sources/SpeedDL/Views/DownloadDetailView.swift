import SwiftUI
import SwiftData

struct DownloadDetailView: View {
    let taskId: UUID
    @Environment(DownloadEngine.self) private var engine
    @Environment(\.modelContext) private var modelContext
    @Query private var tasks: [DownloadTask]
    @State private var selectedTab = 0
    @State private var speedLimitText = ""
    @State private var showCompletionDialog = false

    private var task: DownloadTask? { tasks.first { $0.id == taskId } }
    private var active: ActiveDownload? { engine.activeDownloads[taskId] }
    private var progressValue: Double { active?.progress ?? task?.progress ?? 0 }

    var body: some View {
        if let task {
            VStack(spacing: 0) {
                // Tabs
                Picker("", selection: $selectedTab) {
                    Text("Download status").tag(0)
                    Text("Speed Limiter").tag(1)
                    Text("Options on completion").tag(2)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.top, 8)
                .padding(.bottom, 4)

                Divider()

                switch selectedTab {
                case 0: downloadStatusTab(task)
                case 1: speedLimiterTab(task)
                case 2: optionsOnCompletionTab(task)
                default: EmptyView()
                }
            }
            .navigationTitle(windowTitle(task))
            .frame(minWidth: 520, minHeight: 440)
            .onReceive(NotificationCenter.default.publisher(for: .downloadCompleted)) { notification in
                if let completedId = notification.object as? UUID, completedId == taskId {
                    showCompletionDialog = true
                }
            }
            .sheet(isPresented: $showCompletionDialog) {
                completionDialog(task)
            }
        } else {
            ContentUnavailableView("Download Not Found", systemImage: "questionmark.circle")
                .frame(width: 520, height: 200)
        }
    }

    // MARK: - Completion Dialog

    private func completionDialog(_ task: DownloadTask) -> some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(.green)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Download complete")
                        .font(.headline)
                    Text("Downloaded \(FormatUtils.fileSize(task.fileSize))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    Text("Address:")
                        .foregroundStyle(.secondary)
                        .frame(width: 60, alignment: .trailing)
                    Text(task.url)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }

                HStack(alignment: .top) {
                    Text("Saved as:")
                        .foregroundStyle(.secondary)
                        .frame(width: 60, alignment: .trailing)
                    Text("\(task.savePath)/\(task.fileName)")
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
            }
            .font(.caption)

            Divider()

            HStack(spacing: 12) {
                Button("Open") {
                    let path = "\(task.savePath)/\(task.fileName)"
                    NSWorkspace.shared.open(URL(fileURLWithPath: path))
                    showCompletionDialog = false
                }
                .keyboardShortcut(.defaultAction)

                Button("Open Folder") {
                    let path = "\(task.savePath)/\(task.fileName)"
                    NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: task.savePath)
                    showCompletionDialog = false
                }

                Spacer()

                Button("Close") {
                    showCompletionDialog = false
                }
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    // MARK: - Window Title

    private func windowTitle(_ task: DownloadTask) -> String {
        if task.state == .completed { return task.fileName }
        return "\(Int(progressValue * 100))% \(task.fileName)"
    }

    // MARK: - Tab 1: Download Status

    private func downloadStatusTab(_ task: DownloadTask) -> some View {
        VStack(spacing: 0) {
            // Info section
            VStack(alignment: .leading, spacing: 6) {
                Text(task.url)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Divider().padding(.vertical, 2)

                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 5) {
                    infoRow("Status", statusText(task), statusColor(task))
                    infoRow("File size", fileSizeText(task), .primary)
                    infoRow("Downloaded", downloadedText(task), .primary)
                    infoRow("Transfer rate", speedText, .blue)
                    infoRow("Time left", timeLeftText, .primary)
                    infoRow("Resume capability",
                            task.supportsRange ? "Yes" : "No",
                            task.supportsRange ? .green : .red)
                }
                .font(.caption)

                Spacer().frame(height: 6)

                HStack(spacing: 8) {
                    ProgressView(value: progressValue)
                        .tint(progressTint(task))
                    Text("\(Int(progressValue * 100))%")
                        .font(.caption.bold())
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 36, alignment: .trailing)
                }
            }
            .padding()

            // Pause / Resume buttons
            HStack {
                Spacer()

                if task.isActive {
                    Button("Pause") {
                        Task { await engine.pauseDownload(taskId: task.id) }
                        task.state = .paused
                    }
                } else if task.state == .paused || task.state == .failed {
                    Button("Resume") {
                        engine.resumeDownload(task: task, modelContext: modelContext)
                    }
                } else if task.state == .completed {
                    Button("Open File") {
                        let path = "\(task.savePath)/\(task.fileName)"
                        NSWorkspace.shared.open(URL(fileURLWithPath: path))
                    }
                    Button("Show in Finder") {
                        let path = "\(task.savePath)/\(task.fileName)"
                        NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: task.savePath)
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 6)

            Divider()

            // Connections section
            connectionsSection(task)
        }
    }

    // MARK: - Tab 2: Speed Limiter

    private func speedLimiterTab(_ task: DownloadTask) -> some View {
        let limitEnabled = Binding<Bool>(
            get: { task.speedLimit > 0 },
            set: { enabled in
                if enabled {
                    let kbs = Int64(max(Double(speedLimitText) ?? 100, 100))
                    speedLimitText = "\(kbs)"
                    task.speedLimit = kbs * 1024
                    try? modelContext.save()
                } else {
                    task.speedLimit = 0
                    try? modelContext.save()
                }
                engine.applySpeedLimit(taskId: task.id, bytesPerSecond: task.speedLimit)
            }
        )

        return VStack(alignment: .leading, spacing: 16) {
            Toggle("Limit download speed for this file", isOn: limitEnabled)

            if task.speedLimit > 0 {
                HStack(spacing: 8) {
                    Text("Max speed:")
                        .foregroundStyle(.secondary)
                    TextField("KB/s", text: $speedLimitText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 100)
                        .onSubmit { applySpeedLimitFromText(task) }
                    Text("KB/s")
                        .foregroundStyle(.secondary)

                    Button("Apply") {
                        applySpeedLimitFromText(task)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                Text("Set to 0 to remove the limit")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text("Global speed limit")
                    .font(.caption.bold())

                HStack(spacing: 8) {
                    let globalLimit = AppSettings.shared.globalSpeedLimit
                    Text(globalLimit > 0 ? FormatUtils.speed(Double(globalLimit)) : "Unlimited")
                        .foregroundStyle(.secondary)
                    Text("(set in Preferences)")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .font(.caption)
            }

            Spacer()
        }
        .padding()
        .onAppear {
            let kbs = task.speedLimit / 1024
            speedLimitText = kbs > 0 ? "\(kbs)" : "100"
        }
    }

    private func applySpeedLimitFromText(_ task: DownloadTask) {
        let kbs = Int64(speedLimitText) ?? 0
        if kbs <= 0 {
            task.speedLimit = 0
        } else {
            task.speedLimit = kbs * 1024
        }
        try? modelContext.save()
        engine.applySpeedLimit(taskId: task.id, bytesPerSecond: task.speedLimit)
    }

    // MARK: - Tab 3: Options on Completion

    private func optionsOnCompletionTab(_ task: DownloadTask) -> some View {
        let openBinding = Binding<Bool>(
            get: { task.openOnComplete },
            set: {
                task.openOnComplete = $0
                try? modelContext.save()
            }
        )
        let finderBinding = Binding<Bool>(
            get: { task.showInFinderOnComplete },
            set: {
                task.showInFinderOnComplete = $0
                try? modelContext.save()
            }
        )

        return VStack(alignment: .leading, spacing: 16) {
            Toggle("Open file when download completes", isOn: openBinding)
            Toggle("Show in Finder when complete", isOn: finderBinding)

            Divider()

            Toggle("Play notification sound", isOn: .init(
                get: { AppSettings.shared.playSoundOnComplete },
                set: { AppSettings.shared.playSoundOnComplete = $0 }
            ))
            Toggle("Show notification", isOn: .init(
                get: { AppSettings.shared.showNotifications },
                set: { AppSettings.shared.showNotifications = $0 }
            ))

            Divider()

            HStack {
                Text("Save to:")
                    .foregroundStyle(.secondary)
                Text(task.savePath)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            .font(.caption)

            Spacer()
        }
        .padding()
    }

    // MARK: - Connections Section

    private func connectionsSection(_ task: DownloadTask) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Start positions and download progress by connections")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let active, !active.segments.isEmpty {
                segmentBar(active.segments, fileSize: task.fileSize)
                segmentTable(active.segments)
            } else if task.state == .completed {
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("Download complete")
                }
                .font(.caption)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("Waiting for connection...")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding()
    }

    // MARK: - Segment Bar

    private func segmentBar(_ segments: [LiveSegment], fileSize: Int64) -> some View {
        GeometryReader { geo in
            let totalWidth = geo.size.width
            HStack(spacing: 1) {
                ForEach(segments.sorted(by: { $0.startByte < $1.startByte })) { segment in
                    let segWidth = fileSize > 0
                        ? totalWidth * CGFloat(segment.totalBytes) / CGFloat(fileSize)
                        : totalWidth / CGFloat(segments.count)

                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.gray.opacity(0.15))
                        Rectangle()
                            .fill(segmentFill(segment))
                            .frame(width: max(segWidth, 2) * segment.progress)
                    }
                    .frame(width: max(segWidth, 2))
                }
            }
        }
        .frame(height: 20)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(.quaternary))
    }

    // MARK: - Segment Table

    private func segmentTable(_ segments: [LiveSegment]) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("N.")
                    .frame(width: 30, alignment: .leading)
                Text("Downloaded")
                    .frame(width: 100, alignment: .trailing)
                Text("Speed")
                    .frame(width: 80, alignment: .trailing)
                Text("Info")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.caption.bold())
            .foregroundStyle(.secondary)
            .padding(.vertical, 4)
            .padding(.horizontal, 8)

            Divider()

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(segments.sorted(by: { $0.index < $1.index })) { segment in
                        HStack {
                            Text("\(segment.index + 1)")
                                .frame(width: 30, alignment: .leading)
                            Text(FormatUtils.fileSize(segment.bytesDownloaded))
                                .monospacedDigit()
                                .frame(width: 100, alignment: .trailing)
                            Text(segment.state == .downloading
                                 ? FormatUtils.speed(segment.speed) : "")
                                .monospacedDigit()
                                .frame(width: 80, alignment: .trailing)
                            Text(segmentStatusText(segment))
                                .foregroundStyle(segmentFill(segment))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(.caption)
                        .padding(.vertical, 3)
                        .padding(.horizontal, 8)
                        .background(segment.index % 2 == 0
                                    ? Color.clear
                                    : Color.gray.opacity(0.04))
                    }
                }
            }
        }
        .background(.background)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(.quaternary))
    }

    // MARK: - Helpers

    private func infoRow(_ label: String, _ value: String, _ color: Color) -> some View {
        GridRow {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 120, alignment: .trailing)
            Text(value)
                .foregroundStyle(color)
                .fontWeight(label == "Transfer rate" ? .semibold : .regular)
                .monospacedDigit()
        }
    }

    private func statusText(_ task: DownloadTask) -> String {
        let state = active?.state ?? task.state
        switch state {
        case .queued: return "Queued"
        case .probing: return "Connecting..."
        case .downloading: return "Receiving data..."
        case .paused: return "Paused"
        case .completed: return "Complete"
        case .failed: return task.errorMessage ?? "Failed"
        case .merging: return "Assembling file..."
        case .scheduled: return "Scheduled"
        }
    }

    private func statusColor(_ task: DownloadTask) -> Color {
        let state = active?.state ?? task.state
        switch state {
        case .downloading: return .blue
        case .paused: return .orange
        case .completed: return .green
        case .failed: return .red
        case .merging: return .purple
        default: return .secondary
        }
    }

    private func fileSizeText(_ task: DownloadTask) -> String {
        task.fileSize > 0 ? FormatUtils.fileSize(task.fileSize) : "Unknown"
    }

    private func downloadedText(_ task: DownloadTask) -> String {
        let downloaded = active?.totalDownloaded ?? task.bytesDownloaded
        let pct = progressValue * 100
        if task.fileSize > 0 {
            return "\(FormatUtils.fileSize(downloaded)) (\(String(format: "%.2f", pct)) %)"
        }
        return FormatUtils.fileSize(downloaded)
    }

    private var speedText: String {
        guard let active, active.state == .downloading else { return "0 B/s" }
        return FormatUtils.speed(active.speedTracker.averageSpeed)
    }

    private var timeLeftText: String {
        guard let active, active.state == .downloading else { return "" }
        let eta = active.speedTracker.estimatedTimeRemaining
        return eta > 0 ? FormatUtils.timeRemaining(eta) : "Calculating..."
    }

    private func progressTint(_ task: DownloadTask) -> Color {
        switch active?.state ?? task.state {
        case .downloading: return .blue
        case .paused: return .orange
        case .completed: return .green
        case .failed: return .red
        case .merging: return .purple
        default: return .blue
        }
    }

    private func segmentFill(_ segment: LiveSegment) -> Color {
        switch segment.state {
        case .downloading: return .blue
        case .completed: return .green
        case .failed: return .red
        case .paused: return .orange
        case .pending: return .gray.opacity(0.3)
        }
    }

    private func segmentStatusText(_ segment: LiveSegment) -> String {
        switch segment.state {
        case .downloading: return "Receiving data..."
        case .completed: return "Complete"
        case .failed: return "Error"
        case .paused: return "Paused"
        case .pending: return "Waiting..."
        }
    }
}
