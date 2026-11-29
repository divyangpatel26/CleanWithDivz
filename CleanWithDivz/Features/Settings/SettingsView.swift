import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsTab().tabItem { Label("General", systemImage: "gearshape") }
            ScanningSettingsTab().tabItem { Label("Scanning", systemImage: "magnifyingglass") }
            CleaningSettingsTab().tabItem { Label("Cleaning", systemImage: "trash") }
            AboutSettingsTab().tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 600, height: 500)
    }
}

private struct GeneralSettingsTab: View {
    @Environment(AppSettings.self) private var settings
    @State private var notificationsDenied = false

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $settings.appearance) {
                    ForEach(AppearancePreference.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section("Menu Bar") {
                Toggle("Show CleanWithDivz in the menu bar", isOn: $settings.showMenuBarIcon)
                Toggle("Open the main window when CleanWithDivz starts", isOn: $settings.openWindowAtLaunch)
                    .disabled(!settings.showMenuBarIcon)
                Text("While the menu bar icon is shown, closing the window or quitting from the Dock (⌘Q) keeps CleanWithDivz running in the menu bar. To stop it completely, use the power button in the menu bar dashboard or ⌥⌘Q.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Startup") {
                Toggle("Launch at login", isOn: Binding(get: { settings.launchAtLogin }, set: { settings.setLaunchAtLogin($0) }))
                if let message = settings.launchAtLoginMessage {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Notifications") {
                Toggle("Notify when scans and cleanups finish in the background", isOn: Binding(
                    get: { settings.notificationsEnabled },
                    set: { enabled in
                        if enabled {
                            Task {
                                let granted = await NotificationService.requestAuthorization()
                                settings.notificationsEnabled = granted
                                notificationsDenied = !granted
                            }
                        } else {
                            settings.notificationsEnabled = false
                        }
                    }))
                if notificationsDenied {
                    Text("Notifications are turned off for CleanWithDivz in System Settings › Notifications.")
                        .font(.caption).foregroundStyle(Theme.warning)
                }
            }
            Section("Privacy") {
                LabeledContent("Full Disk Access") {
                    HStack {
                        Text(PermissionService.hasFullDiskAccess() ? "Granted" : "Not granted")
                            .foregroundStyle(PermissionService.hasFullDiskAccess() ? Theme.success : Theme.warning)
                        Button("Open System Settings", action: PermissionService.openFullDiskAccessSettings)
                    }
                }
                Text("Optional. Lets scans include folders macOS protects, such as other apps' containers. CleanWithDivz never changes privacy settings itself.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct ScanningSettingsTab: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("Large Files — Default Scan Locations") {
                ForEach(settings.largeFileScanLocations, id: \.self) { path in
                    pathRow(path, symbol: "folder.fill") { settings.removeScanLocation(path) }
                }
                Button("Add Folder…") {
                    settings.addScanLocations(FinderActions.chooseFolders(message: "Choose default folders to scan"))
                }
            }
            Section("Excluded Folders") {
                ForEach(settings.excludedFolders, id: \.self) { path in
                    pathRow(path, symbol: "nosign") { settings.removeExcludedFolder(path) }
                }
                Button("Exclude Folder…") {
                    settings.addExcludedFolders(FinderActions.chooseFolders(message: "Choose folders to exclude"))
                }
                Button("Restore Defaults", action: settings.resetScanLocations)
            }
            Section("Preferences") {
                Stepper(value: $settings.largeFileThresholdMB, in: 10...100_000, step: 50) {
                    LabeledContent("Large file threshold", value: settings.largeFileThresholdBytes.formattedBytes)
                }
                Toggle("Include hidden files in Large Files", isOn: $settings.includeHiddenFiles)
                Toggle("Leave caches of running apps unselected", isOn: $settings.skipRunningAppCaches)
                Stepper(value: $settings.diagnosticReportAgeDays, in: 0...365) {
                    LabeledContent("Diagnostic reports older than", value: "\(settings.diagnosticReportAgeDays) days")
                }
                Stepper(value: $settings.tempFileAgeDays, in: 1...90) {
                    LabeledContent("Temporary files older than", value: "\(settings.tempFileAgeDays) days")
                }
            }
        }
        .formStyle(.grouped)
    }

    private func pathRow(_ path: String, symbol: String, remove: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: symbol).foregroundStyle(.secondary)
            Text((path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
            Spacer()
            Button(role: .destructive, action: remove) { Image(systemName: "minus.circle.fill") }
                .buttonStyle(.plain).foregroundStyle(.secondary).help("Remove")
        }
    }
}

private struct CleaningSettingsTab: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AppState.self) private var app
    @State private var confirmClear = false

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("Safety") {
                Toggle("Always confirm before cleaning", isOn: $settings.confirmBeforeCleaning)
                Toggle("Move files to Trash instead of deleting them", isOn: $settings.moveToTrash)
                if !settings.moveToTrash {
                    Label("System Junk will be deleted permanently. Large files and uninstalled apps always go to the Trash.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(Theme.warning)
                }
            }
            Section {
                if app.history.records.isEmpty {
                    Text("No cleanups yet.").foregroundStyle(.secondary)
                } else {
                    ForEach(app.history.records.prefix(100)) { record in
                        HStack {
                            Image(systemName: record.source.symbol).foregroundStyle(Theme.blue).frame(width: 20)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(record.summary).lineLimit(1)
                                Text("\(record.date.shortDisplay) · \(record.itemCount) removed\(record.failedCount > 0 ? ", \(record.failedCount) failed" : "") · \(record.mode == .trash ? "Trash" : "Deleted")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(record.bytes.formattedBytes).monospacedDigit()
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Cleanup History")
                    Spacer()
                    Text("Total \(app.history.totalRecovered.formattedBytes)").foregroundStyle(.secondary)
                    Button("Clear…") { confirmClear = true }.disabled(app.history.records.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Clear cleanup history?", isPresented: $confirmClear) {
            Button("Clear History", role: .destructive, action: app.history.clear)
        } message: {
            Text("This only removes the log. Files in the Trash are not affected.")
        }
    }
}

private struct AboutSettingsTab: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(width: 96, height: 96)
            Text("CleanWithDivz").font(.heroTitle)
            Text(version).foregroundStyle(.secondary)
            Text("Developed by Divz").font(.callout)
            Divider().frame(width: 320)
            VStack(alignment: .leading, spacing: 8) {
                Label("All scanning happens locally on your Mac.", systemImage: "lock.shield")
                Label("No analytics or accounts. The only network use is the speed test you start (speed.cloudflare.com).", systemImage: "network")
                Label("Files are moved to the Trash and only after you confirm.", systemImage: "trash")
                Label("macOS privacy protections are respected, never bypassed.", systemImage: "hand.raised")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            Text("© 2026 Divz").font(.caption).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}
