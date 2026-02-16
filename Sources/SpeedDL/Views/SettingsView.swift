import SwiftUI

struct SettingsView: View {
    @State private var settings = AppSettings.shared

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("General", systemImage: "gear") }

            connectionTab
                .tabItem { Label("Connection", systemImage: "network") }

            browserTab
                .tabItem { Label("Browser", systemImage: "safari") }

            notificationTab
                .tabItem { Label("Notifications", systemImage: "bell") }
        }
        .frame(width: 480, height: 340)
    }

    // MARK: - General

    private var generalTab: some View {
        Form {
            Section("Downloads") {
                HStack {
                    TextField("Default save location", text: $settings.defaultSavePath)
                        .textFieldStyle(.roundedBorder)

                    Button("Browse...") {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        if panel.runModal() == .OK, let url = panel.url {
                            settings.defaultSavePath = url.path
                        }
                    }
                }

                Stepper("Max concurrent downloads: \(settings.maxConcurrentDownloads)",
                        value: $settings.maxConcurrentDownloads, in: 1...10)
            }

            Section("Clipboard") {
                Toggle("Monitor clipboard for download URLs", isOn: $settings.monitorClipboard)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: - Connection

    private var connectionTab: some View {
        Form {
            Section("Segments") {
                Picker("Default segments per download", selection: $settings.defaultSegmentCount) {
                    Text("Auto (based on file size)").tag(0)
                    Text("1 (No splitting)").tag(1)
                    Text("4 segments").tag(4)
                    Text("8 segments").tag(8)
                    Text("16 segments").tag(16)
                    Text("32 segments").tag(32)
                }
            }

            Section("Speed Limit") {
                let limitMB = Binding(
                    get: { Double(settings.globalSpeedLimit) / 1_048_576.0 },
                    set: { settings.globalSpeedLimit = Int64($0 * 1_048_576.0) }
                )

                Toggle("Enable speed limit", isOn: Binding(
                    get: { settings.globalSpeedLimit > 0 },
                    set: { if !$0 { settings.globalSpeedLimit = 0 } else { settings.globalSpeedLimit = 1_048_576 } }
                ))

                if settings.globalSpeedLimit > 0 {
                    HStack {
                        Slider(value: limitMB, in: 0.1...100, step: 0.1)
                        Text(String(format: "%.1f MB/s", limitMB.wrappedValue))
                            .monospacedDigit()
                            .frame(width: 80)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: - Browser

    private var browserTab: some View {
        Form {
            Section("Safari Extension") {
                Toggle("Auto-capture downloads from browser", isOn: $settings.autoCaptureBrowser)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Captured file extensions:")
                        .font(.caption)
                    TextField("Extensions (comma-separated)", text: $settings.capturedFileExtensions)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.caption, design: .monospaced))
                }
            }

            Section("Setup") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("To enable the Safari extension:")
                        .font(.callout.bold())
                    Text("1. Open Safari → Settings → Extensions")
                    Text("2. Enable \"SpeedDL\"")
                    Text("3. Grant permission for all websites")
                }
                .font(.callout)
                .foregroundStyle(.secondary)

                Button("Open Safari Extension Settings") {
                    // SFSafariApplication.showPreferencesForExtension would go here
                    // For now, open Safari preferences
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Safari.Extensions")!)
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    // MARK: - Notifications

    private var notificationTab: some View {
        Form {
            Section("Notifications") {
                Toggle("Show notification on download complete", isOn: $settings.showNotifications)
                Toggle("Play sound on complete", isOn: $settings.playSoundOnComplete)
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}
