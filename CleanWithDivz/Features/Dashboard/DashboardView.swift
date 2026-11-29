import SwiftUI

/// The first screen: real Mac information and the Smart Scan button.
struct DashboardView: View {
    let vm: SmartScanViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                VStack(spacing: 8) {
                    Text(greeting).font(.heroTitle)
                    Text("Run a Smart Scan to find junk, large files and app data on \(vm.systemInfo.deviceName). Nothing is removed until you review it.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 520)
                }
                .padding(.top, 24)

                ScanButton(mode: .idle, title: "Scan", action: vm.start)
                    .help("Start Smart Scan (Return)")

                if !vm.hasFullDiskAccess {
                    FullDiskAccessBanner(onOpenSettings: PermissionService.openFullDiskAccessSettings,
                                         onRecheck: vm.refreshEnvironment)
                        .frame(maxWidth: 860)
                }

                HStack(alignment: .top, spacing: 16) {
                    MacInfoCard(info: vm.systemInfo)
                    StorageUsageCard(disk: vm.disk)
                    LastScanCard(date: vm.lastScanDate, summary: vm.lastScanSummary)
                }
                .frame(maxWidth: 980)
            }
            .padding(Theme.pagePadding)
            .frame(maxWidth: .infinity)
        }
        .onAppear(perform: vm.refreshEnvironment)
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<18: return "Good afternoon"
        default: return "Good evening"
        }
    }
}

private struct MacInfoCard: View {
    let info: SystemInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                GradientIcon(symbol: "laptopcomputer", colors: [Theme.blue, Theme.purple], size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.deviceName).font(.sectionTitle).lineLimit(1)
                    Text(info.osVersion).font(.caption).foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                DetailRow(label: "Model", value: info.modelIdentifier)
                DetailRow(label: "Processor", value: info.chip)
                DetailRow(label: "Memory", value: ByteCountFormatter.string(fromByteCount: info.memory, countStyle: .memory))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

private struct LastScanCard: View {
    let date: Date?
    let summary: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                GradientIcon(symbol: "clock.fill", colors: [Theme.cyan, Theme.teal], size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Last Scan").font(.sectionTitle)
                    Text(date?.relativeDisplay ?? "Never").font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(summary ?? "Run your first Smart Scan to see what can be cleaned.")
                .font(.callout)
                .foregroundStyle(summary == nil ? .secondary : .primary)
                .fixedSize(horizontal: false, vertical: true)
            if let date {
                Text(date.shortDisplay).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
