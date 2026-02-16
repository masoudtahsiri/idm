import SwiftUI
import SwiftData

struct AddDownloadSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(DownloadEngine.self) private var engine
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openWindow) private var openWindow

    @State private var urlString = ""
    @State private var fileName = ""
    @State private var savePath = AppSettings.shared.defaultSavePath
    @State private var segmentCount = AppSettings.shared.defaultSegmentCount
    @State private var priority = DownloadPriority.normal
    @State private var scheduleDownload = false
    @State private var scheduledDate = Date()
    @State private var expectedChecksum = ""

    @State private var isProbing = false
    @State private var probeResult: ProbeResult?
    @State private var probeError: String?

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("New Download")
                    .font(.headline)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()

            Divider()

            // Form
            Form {
                Section("URL") {
                    HStack {
                        TextField("Enter download URL", text: $urlString)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { probeURL() }

                        Button {
                            if let clipboardString = NSPasteboard.general.string(forType: .string) {
                                urlString = clipboardString.trimmingCharacters(in: .whitespacesAndNewlines)
                                probeURL()
                            }
                        } label: {
                            Image(systemName: "doc.on.clipboard")
                        }
                        .help("Paste from clipboard")

                        Button("Probe") { probeURL() }
                            .disabled(urlString.isEmpty || isProbing)
                    }

                    if isProbing {
                        HStack {
                            ProgressView()
                                .scaleEffect(0.6)
                            Text("Checking URL...")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if let error = probeError {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    if let probe = probeResult {
                        probeInfoView(probe)
                    }
                }

                Section("Save As") {
                    TextField("File name", text: $fileName)
                        .textFieldStyle(.roundedBorder)

                    HStack {
                        TextField("Save to", text: $savePath)
                            .textFieldStyle(.roundedBorder)

                        Button("Browse...") {
                            let panel = NSOpenPanel()
                            panel.canChooseDirectories = true
                            panel.canChooseFiles = false
                            panel.allowsMultipleSelection = false
                            if panel.runModal() == .OK, let url = panel.url {
                                savePath = url.path
                            }
                        }
                    }
                }

                Section("Options") {
                    Picker("Segments", selection: $segmentCount) {
                        Text("Auto").tag(0)
                        Text("1 (No splitting)").tag(1)
                        Text("4").tag(4)
                        Text("8").tag(8)
                        Text("16").tag(16)
                        Text("32").tag(32)
                    }

                    Picker("Priority", selection: $priority) {
                        ForEach(DownloadPriority.allCases, id: \.self) { p in
                            Text(p.label).tag(p)
                        }
                    }

                    Toggle("Schedule download", isOn: $scheduleDownload)
                    if scheduleDownload {
                        DatePicker("Start at", selection: $scheduledDate, in: Date()...)
                    }

                    TextField("Expected checksum (optional)", text: $expectedChecksum)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.caption, design: .monospaced))
                }
            }
            .formStyle(.grouped)

            Divider()

            // Actions
            HStack {
                Spacer()

                Button("Start Download") {
                    startDownload()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(urlString.isEmpty)
            }
            .padding()
        }
        .frame(width: 550, height: 520)
        .onAppear {
            // Auto-paste from clipboard if it looks like a URL
            if let clip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
               clip.hasPrefix("http://") || clip.hasPrefix("https://") || clip.hasPrefix("ftp://") {
                urlString = clip
                probeURL()
            }
        }
    }

    // MARK: - Probe Info

    @ViewBuilder
    private func probeInfoView(_ probe: ProbeResult) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label("File", systemImage: "doc")
                Text(probe.fileName)
                    .fontWeight(.medium)
            }
            .font(.caption)

            HStack(spacing: 16) {
                if probe.fileSize > 0 {
                    HStack {
                        Label("Size", systemImage: "internaldrive")
                        Text(FormatUtils.fileSize(probe.fileSize))
                    }
                }

                HStack {
                    Label("Range", systemImage: probe.supportsRange ? "checkmark.circle.fill" : "xmark.circle")
                    Text(probe.supportsRange ? "Supported" : "Not supported")
                        .foregroundStyle(probe.supportsRange ? .green : .red)
                }

                if probe.supportsRange, probe.fileSize > 0 {
                    HStack {
                        Label("Segments", systemImage: "rectangle.split.3x1")
                        Text("\(AppSettings.segmentCount(forFileSize: probe.fileSize, singleConnectionSpeed: probe.singleConnectionSpeed))")
                    }
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(8)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 6))
    }

    // MARK: - Actions

    private func probeURL() {
        guard let url = URL(string: urlString) else {
            probeError = "Invalid URL"
            return
        }

        isProbing = true
        probeError = nil
        probeResult = nil

        Task {
            do {
                let result = try await engine.probe(url: url)
                probeResult = result
                if fileName.isEmpty {
                    fileName = result.fileName
                }
                // Don't override segmentCount when Auto — let the engine decide at download time
            } catch {
                probeError = error.localizedDescription
            }
            isProbing = false
        }
    }

    private func startDownload() {
        let task = DownloadTask(
            url: urlString,
            fileName: fileName.isEmpty ? "download" : fileName,
            fileSize: probeResult?.fileSize ?? 0,
            savePath: savePath,
            segmentCount: segmentCount
        )
        task.priority = priority
        task.supportsRange = probeResult?.supportsRange ?? false
        task.etag = probeResult?.etag
        task.lastModified = probeResult?.lastModified
        task.category = DownloadCategory.categorize(filename: task.fileName)

        if scheduleDownload {
            task.scheduledDate = scheduledDate
            task.state = .scheduled
        }

        if !expectedChecksum.isEmpty {
            task.expectedChecksum = expectedChecksum
        }

        modelContext.insert(task)
        try? modelContext.save()

        if !scheduleDownload {
            engine.startDownload(task: task, modelContext: modelContext)
        }

        dismiss()

        // Auto-open IDM-style progress window
        if !scheduleDownload {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                openWindow(value: task.id)
            }
        }
    }
}
