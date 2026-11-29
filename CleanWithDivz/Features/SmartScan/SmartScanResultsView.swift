import SwiftUI

struct SmartScanResultsView: View {
    @Environment(AppState.self) private var app
    let vm: SmartScanViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                header
                recommendation
                HStack(alignment: .top, spacing: 16) {
                    junkCard
                    largeFilesCard
                    appsCard
                }
                if let report = vm.report { footnote(report) }
            }
            .padding(Theme.pagePadding)
            .frame(maxWidth: 1100)
            .frame(maxWidth: .infinity)
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            GradientIcon(symbol: "checkmark", colors: [Theme.teal, Theme.success], size: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text("Scan complete").font(.heroTitle)
                Text("Review what was found below. Nothing has been changed on your Mac.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Dashboard", systemImage: "house", action: vm.showDashboard).buttonStyle(SecondaryButtonStyle())
            Button("Scan Again", systemImage: "arrow.clockwise", action: vm.start).buttonStyle(SecondaryButtonStyle())
        }
    }

    @ViewBuilder
    private var recommendation: some View {
        if vm.junkSelectedBytes > 0 {
            HStack(spacing: 16) {
                GradientIcon(symbol: "sparkles", colors: Theme.brandColors, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Recommended: clean \(vm.junkSelectedBytes.formattedBytes) of system junk")
                        .font(.sectionTitle)
                    Text("Caches, logs and temporary files are safe to remove — apps recreate them when needed. Caches of running apps are left unselected.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button("Review") { app.select(.systemJunk) }.buttonStyle(SecondaryButtonStyle())
                Button("Clean \(vm.junkSelectedBytes.formattedBytes)") { vm.junk.requestClean(source: .smartScan) }
                    .buttonStyle(PrimaryButtonStyle(colors: Theme.brandColors, large: true))
            }
            .card(padding: 18)
        } else {
            HStack(spacing: 14) {
                Image(systemName: "checkmark.seal.fill").font(.title).foregroundStyle(Theme.success)
                Text(vm.junkBytes > 0 ? "No junk is selected for cleaning." : "No system junk needs cleaning right now.")
                    .font(.sectionTitle)
                Spacer()
            }
            .card(padding: 18)
        }
    }

    private var junkCard: some View {
        ResultCard(title: "System Junk", symbol: SidebarItem.systemJunk.symbol, colors: SidebarItem.systemJunk.colors,
                   headline: vm.junkBytes.formattedBytes, caption: "\(vm.junkCount.formattedCount) items can be cleaned",
                   buttonTitle: "Review Junk", action: { app.select(.systemJunk) }) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(vm.topJunkCategories.prefix(4), id: \.0) { category, size in
                    row(category.title, size.formattedBytes)
                }
            }
        }
    }

    private var largeFilesCard: some View {
        ResultCard(title: "Large Files", symbol: SidebarItem.largeFiles.symbol, colors: SidebarItem.largeFiles.colors,
                   headline: vm.largeFilesBytes.formattedBytes,
                   caption: "\(vm.largeFilesList.count.formattedCount) files over \(app.settings.largeFileThresholdBytes.formattedBytes)",
                   buttonTitle: "Review Large Files", action: { app.select(.largeFiles) }) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(vm.largeFilesList.prefix(4)) { file in
                    row(file.name, file.size.formattedBytes)
                }
            }
        }
    }

    private var appsCard: some View {
        ResultCard(title: "Applications", symbol: SidebarItem.uninstaller.symbol, colors: SidebarItem.uninstaller.colors,
                   headline: "\(vm.appCount.formattedCount) apps",
                   caption: "\(vm.appsBytes.formattedBytes) installed · \(vm.appSupportBytes.formattedBytes) of app data",
                   buttonTitle: "Open Uninstaller", action: { app.select(.uninstaller) }) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(vm.largestApps) { item in
                    row(item.name, item.size.formattedBytes)
                }
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 6)
            Text(value).monospacedDigit().foregroundStyle(.secondary)
        }
        .font(.callout)
    }

    private func footnote(_ report: SmartScanReport) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle")
            Text("Scanned \(report.filesScanned.formattedCount) files in \(report.foldersScanned.formattedCount) folders in \(Duration.seconds(report.duration).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated))).")
            if report.unreadableItems > 0 {
                Text("\(report.unreadableItems.formattedCount) items couldn't be read.")
                if !vm.hasFullDiskAccess {
                    Button("Grant Full Disk Access", action: PermissionService.openFullDiskAccessSettings).buttonStyle(.link)
                }
            }
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}
