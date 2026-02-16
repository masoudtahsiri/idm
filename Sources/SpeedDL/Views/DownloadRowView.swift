import SwiftUI

struct DownloadRowView: View {
    let task: DownloadTask
    @Environment(DownloadEngine.self) private var engine

    private var active: ActiveDownload? {
        engine.activeDownloads[task.id]
    }

    /// Smoothed speed from SpeedTracker (rolling 10s average) — stable, no flicker
    private var totalSpeed: Double {
        active?.speedTracker.averageSpeed ?? 0
    }

    private var downloaded: Int64 {
        active?.totalDownloaded ?? 0
    }

    private var eta: TimeInterval {
        active?.speedTracker.estimatedTimeRemaining ?? 0
    }

    private var progressValue: Double {
        active?.progress ?? task.progress
    }

    var body: some View {
        HStack(spacing: 12) {
            fileIcon
                .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 4) {
                // Row 1: file name + state
                HStack {
                    Text(task.fileName)
                        .font(.system(.body, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer()

                    stateLabel
                }

                // Row 2: progress bar
                if task.isActive || task.state == .paused {
                    ProgressView(value: progressValue)
                        .tint(progressColor)
                }

                // Row 3: speed / downloaded / ETA / progress %
                HStack(spacing: 8) {
                    if let active, active.state == .downloading {
                        // TOTAL SPEED (sum of all segments)
                        Text(FormatUtils.speed(totalSpeed))
                            .foregroundStyle(.blue)
                            .fontWeight(.semibold)
                            .monospacedDigit()

                        Text("•")
                            .foregroundStyle(.tertiary)

                        // Downloaded / Total
                        Text("\(FormatUtils.fileSize(downloaded)) / \(FormatUtils.fileSize(task.fileSize))")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()

                        Text("•")
                            .foregroundStyle(.tertiary)

                        // ETA
                        Text(FormatUtils.timeRemaining(eta))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()

                        Spacer()

                        // Progress %
                        Text(FormatUtils.progress(progressValue))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()

                    } else if task.state == .paused {
                        Text(FormatUtils.fileSize(downloaded))
                            .foregroundStyle(.secondary)
                        Text("•")
                            .foregroundStyle(.tertiary)
                        Text("Paused")
                            .foregroundStyle(.orange)
                        Spacer()
                        Text(FormatUtils.progress(progressValue))
                            .foregroundStyle(.secondary)

                    } else if task.state == .completed {
                        Text(FormatUtils.fileSize(task.fileSize))
                            .foregroundStyle(.secondary)
                        Spacer()

                    } else if task.fileSize > 0 {
                        Text(FormatUtils.fileSize(task.fileSize))
                            .foregroundStyle(.secondary)
                        Spacer()

                    } else {
                        Spacer()
                    }
                }
                .font(.caption)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Subviews

    private var fileIcon: some View {
        let (icon, color): (String, Color) = {
            switch task.category {
            case .documents: return ("doc.fill", .blue)
            case .videos: return ("film.fill", .purple)
            case .music: return ("music.note", .pink)
            case .apps: return ("app.fill", .green)
            case .archives: return ("archivebox.fill", .orange)
            case .images: return ("photo.fill", .teal)
            case .other: return ("doc.fill", .gray)
            }
        }()

        return Image(systemName: icon)
            .font(.title2)
            .foregroundStyle(color)
    }

    @ViewBuilder
    private var stateLabel: some View {
        switch task.state {
        case .queued:
            Label("Queued", systemImage: "clock")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .probing:
            Label("Connecting...", systemImage: "antenna.radiowaves.left.and.right")
                .font(.caption)
                .foregroundStyle(.orange)
        case .downloading:
            Label("\(active?.segments.filter { $0.state == .downloading }.count ?? 0)x", systemImage: "arrow.down")
                .font(.caption)
                .foregroundStyle(.blue)
        case .paused:
            Label("Paused", systemImage: "pause.fill")
                .font(.caption)
                .foregroundStyle(.orange)
        case .merging:
            Label("Merging...", systemImage: "doc.on.doc")
                .font(.caption)
                .foregroundStyle(.purple)
        case .completed:
            Label("Done", systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        case .failed:
            Label(task.errorMessage ?? "Failed", systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.red)
        case .scheduled:
            Label("Scheduled", systemImage: "calendar.badge.clock")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var progressColor: Color {
        switch task.state {
        case .downloading: .blue
        case .paused: .orange
        case .merging: .purple
        case .failed: .red
        default: .blue
        }
    }
}
