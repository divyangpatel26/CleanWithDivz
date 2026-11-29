import SwiftUI

struct StorageAnalyzerView: View {
    @Bindable var vm: StorageAnalyzerViewModel

    var body: some View {
        ZStack {
            FeatureBackground(tint: SidebarItem.storageAnalyzer.tint)
            VStack(spacing: 0) {
                FeatureHeader(item: .storageAnalyzer, title: "Storage Analyzer",
                              subtitle: vm.disk.map { "\($0.used.formattedBytes) used of \($0.total.formattedBytes) on \($0.name)" } ?? "Startup disk")
                GeometryReader { geo in
                    ScrollView {
                        VStack(spacing: 16) {
                            StorageOverviewCard(vm: vm)
                            // Fills the remaining height, but never collapses below a usable treemap size.
                            SpaceLensCard(vm: vm)
                                .frame(height: max(440, geo.size.height - 260))
                        }
                        .padding(.horizontal, Theme.pagePadding)
                        .padding(.bottom, 20)
                    }
                }
            }
        }
        .onAppear { vm.startLensIfNeeded() }
    }
}

private struct StorageOverviewCard: View {
    @Bindable var vm: StorageAnalyzerViewModel

    private var slices: [StorageDonutChart.Slice] {
        guard let disk = vm.disk else { return [] }
        var result: [StorageDonutChart.Slice] = []
        if let breakdown = vm.breakdown {
            for category in StorageCategory.allCases {
                result.append(.init(id: category.id, title: category.title, bytes: breakdown.bytes(for: category), color: category.color))
            }
        } else {
            result.append(.init(id: "used", title: "Used", bytes: disk.used, color: Theme.blue))
        }
        result.append(.init(id: "free", title: "Available", bytes: disk.available, color: Color.primary.opacity(0.08)))
        return result
    }

    var body: some View {
        HStack(alignment: .center, spacing: 28) {
            StorageDonutChart(slices: slices,
                              centerValue: vm.disk.map { "\(Int(($0.usedFraction * 100).rounded()))%" } ?? "—",
                              centerTitle: "used",
                              highlighted: vm.hoveredCategory)
                .frame(width: 170, height: 170)

            VStack(alignment: .leading, spacing: 10) {
                if let breakdown = vm.breakdown {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 18), GridItem(.flexible(), spacing: 18)], alignment: .leading, spacing: 8) {
                        ForEach(StorageCategory.allCases) { category in
                            legendRow(category, bytes: breakdown.bytes(for: category), total: breakdown.disk.total)
                        }
                    }
                    Text("System Data is the disk's used space minus everything that could be measured (macOS, snapshots, other users and \(breakdown.unreadableItems.formattedCount) unreadable items). Measured \(breakdown.date.relativeDisplay).")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else if vm.isAnalyzing {
                    Text("Measuring your files…").font(.sectionTitle)
                    ProgressView(value: vm.analysisFraction).tint(Theme.blue)
                    Text("\(vm.analysisProgress.files.formattedCount) files · \(vm.analysisProgress.bytes.formattedBytes) measured")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    Button("Stop", action: vm.cancelAnalysis).buttonStyle(SecondaryButtonStyle())
                } else {
                    Text("See what's using your disk").font(.sectionTitle)
                    Text("Measure Applications, Documents, Photos, Videos, Audio and other files in your home folder. The remainder is shown as System Data.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if let error = vm.analysisError { Text(error).font(.caption).foregroundStyle(Theme.danger) }
                    Button("Analyze Storage", systemImage: "chart.pie", action: vm.analyzeCategories)
                        .buttonStyle(PrimaryButtonStyle(colors: SidebarItem.storageAnalyzer.colors))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let disk = vm.disk {
                VStack(alignment: .trailing, spacing: 10) {
                    metric("Capacity", disk.total.formattedBytes)
                    metric("Used", disk.used.formattedBytes)
                    metric("Available", disk.available.formattedBytes)
                    if vm.breakdown != nil, !vm.isAnalyzing {
                        Button("Re-analyze", systemImage: "arrow.clockwise", action: vm.analyzeCategories)
                            .buttonStyle(.link)
                    }
                }
                .frame(width: 150, alignment: .trailing)
            }
        }
        .card(padding: 20)
    }

    private func legendRow(_ category: StorageCategory, bytes: Int64, total: Int64) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 3).fill(category.color).frame(width: 10, height: 10)
            Text(category.title).font(.callout).lineLimit(1)
            Spacer(minLength: 4)
            Text(bytes.formattedBytes).font(.callout.weight(.medium)).monospacedDigit()
            Text(total > 0 ? "\(Int((Double(bytes) / Double(total) * 100).rounded()))%" : "")
                .font(.caption).foregroundStyle(.secondary).frame(width: 34, alignment: .trailing)
        }
        .contentShape(Rectangle())
        .onHover { vm.hoveredCategory = $0 ? category.id : nil }
        .help(category.explanation)
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(value).font(.metricSmall).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}
