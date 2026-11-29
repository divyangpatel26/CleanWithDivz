import SwiftUI

struct SidebarView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        List(selection: Binding(get: { Optional(app.selection) }, set: { if let item = $0 { app.select(item) } })) {
            ForEach(SidebarSection.allCases) { section in
                Section(section.rawValue) {
                    ForEach(section.items) { item in
                        SidebarRow(item: item, badge: app.badge(for: item), isScanning: isBusy(item))
                            .tag(item)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top) { BrandHeader() }
        .safeAreaInset(edge: .bottom) { SidebarFooter(disk: app.smartScan.disk) }
        .toolbar(removing: .sidebarToggle)
    }

    private func isBusy(_ item: SidebarItem) -> Bool {
        switch item {
        case .smartScan: app.smartScan.isScanning
        case .systemJunk: app.junk.phase == .scanning
        case .storageAnalyzer: app.storage.isAnalyzing || app.storage.isLoadingLevel
        case .largeFiles: app.largeFiles.phase == .scanning
        case .uninstaller: app.uninstaller.phase == .loading
        }
    }
}

private struct SidebarRow: View {
    let item: SidebarItem
    let badge: String?
    let isScanning: Bool

    var body: some View {
        HStack(spacing: 10) {
            GradientIcon(symbol: item.symbol, colors: item.colors, size: 24)
            Text(item.title).font(.system(size: 13, weight: .medium))
            Spacer(minLength: 4)
            if isScanning {
                ProgressView().controlSize(.small)
            } else if let badge {
                Text(badge)
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }
        }
        .padding(.vertical, 3)
    }
}

private struct BrandHeader: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 0) {
                Text("CleanWithDivz").font(.system(size: 14, weight: .bold, design: .rounded))
                Text("Mac care, done safely").font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }
}

private struct SidebarFooter: View {
    let disk: DiskInfo?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let disk {
                HStack {
                    Image(systemName: "internaldrive").foregroundStyle(.secondary)
                    Text(disk.name).font(.caption.weight(.semibold)).lineLimit(1)
                    Spacer()
                    Text("\(Int((disk.usedFraction * 100).rounded()))%").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                StorageBar(segments: [StorageBar.Segment(id: "used", value: Double(disk.used),
                                                         color: disk.usedFraction > 0.9 ? Theme.danger : Theme.blue)],
                           total: Double(disk.total), height: 6)
                Text("\(disk.available.formattedBytes) available").font(.caption2).foregroundStyle(.secondary)
            }
            SettingsLink {
                Label("Settings", systemImage: "gearshape").font(.callout)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .padding(.top, 2)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.04)))
        .padding(10)
    }
}
