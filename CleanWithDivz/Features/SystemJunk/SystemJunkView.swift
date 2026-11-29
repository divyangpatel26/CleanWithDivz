import SwiftUI

struct SystemJunkView: View {
    @Bindable var vm: SystemJunkViewModel

    var body: some View {
        ZStack {
            FeatureBackground(tint: SidebarItem.systemJunk.tint)
            content.animation(.easeInOut(duration: 0.25), value: vm.phase)
        }
        .toolbar {
            ToolbarItem {
                Button { vm.showInspector.toggle() } label: { Label("Details", systemImage: "sidebar.right") }
                    .disabled(vm.phase != .results)
                    .help("Show details")
            }
        }
        .inspector(isPresented: $vm.showInspector) {
            JunkInspector(item: vm.inspectedItem, isSelected: vm.inspectedItem.map { vm.selectedIDs.contains($0.id) } ?? false) { item, selected in
                vm.setSelected(item, selected)
            }
            .inspectorColumnWidth(min: 260, ideal: 300, max: 380)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch vm.phase {
        case .idle:
            EmptyStateView(symbol: SidebarItem.systemJunk.symbol, colors: SidebarItem.systemJunk.colors,
                           title: "Clean up system junk",
                           message: "Find application caches, browser caches, temporary files, logs, old diagnostic reports and Xcode build data. Nothing is removed until you review and confirm.",
                           actionTitle: "Scan for Junk", action: vm.scan)
        case .scanning:
            LoadingStateView(title: "Looking for junk…", snapshot: vm.progress,
                             colors: SidebarItem.systemJunk.colors, onCancel: vm.cancelScan)
        case .failed(let message):
            ErrorStateView(title: "The scan couldn't finish", message: message, retry: vm.scan)
        case .results:
            if vm.items.isEmpty {
                SuccessStateView(title: "No junk found", message: "Your caches, logs and temporary folders are already tidy.",
                                 actionTitle: "Scan Again", action: vm.scan)
            } else {
                results
            }
        }
    }

    private var results: some View {
        VStack(spacing: 0) {
            FeatureHeader(item: .systemJunk, title: "\(vm.totalSize.formattedBytes) of junk",
                          subtitle: "\(vm.items.count.formattedCount) items found\(vm.lastScanDate.map { " · scanned \($0.relativeDisplay)" } ?? "")") {
                Button("Rescan", systemImage: "arrow.clockwise", action: vm.scan).buttonStyle(SecondaryButtonStyle())
            }
            HStack(alignment: .top, spacing: 16) {
                categoryList.frame(width: 250)
                VStack(spacing: 10) {
                    HStack {
                        SearchBar(text: $vm.searchText, prompt: "Search junk")
                        FilterMenu(title: "Category", options: JunkCategory.allCases, selection: $vm.categoryFilter,
                                   label: \.title, allTitle: "All Categories")
                        Spacer()
                        SortMenu(options: SystemJunkViewModel.SortField.allCases, selection: $vm.sortField, label: \.title)
                    }
                    table
                }
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.bottom, 16)

            SelectionActionBar(selectedCount: vm.selectedIDs.count, selectedSize: vm.selectedSize, totalCount: vm.items.count,
                               onSelectAll: vm.selectAllVisible, onDeselectAll: vm.deselectAllVisible) {
                Button("Clean \(vm.selectedSize.formattedBytes)") { vm.requestClean() }
                    .buttonStyle(PrimaryButtonStyle(colors: SidebarItem.systemJunk.colors, large: true))
                    .disabled(vm.selectedIDs.isEmpty)
            }
        }
    }

    private var categoryList: some View {
        VStack(spacing: 4) {
            CategoryRow(title: "All Junk", symbol: "square.grid.2x2.fill", colors: Theme.brandColors,
                        size: vm.totalSize, count: vm.items.count, isActive: vm.categoryFilter == nil,
                        selectionState: selectionState(selected: vm.selectedIDs.count, total: vm.items.count),
                        onTap: { vm.categoryFilter = nil },
                        onToggle: { $0 ? vm.selectAllVisible() : vm.deselectAllVisible() })
            Divider().padding(.vertical, 4)
            ForEach(JunkCategory.allCases) { category in
                let count = vm.count(of: category)
                CategoryRow(title: category.title, symbol: category.symbol, colors: category.colors,
                            size: vm.size(of: category), count: count, isActive: vm.categoryFilter == category,
                            selectionState: selectionState(selected: vm.selectedCount(of: category), total: count),
                            onTap: { vm.categoryFilter = category },
                            onToggle: { vm.setCategory(category, selected: $0) })
                    .opacity(count == 0 ? 0.5 : 1)
            }
            Spacer(minLength: 0)
            if let filter = vm.categoryFilter {
                Text(filter.explanation).font(.caption).foregroundStyle(.secondary).padding(8)
            }
        }
        .card(padding: 10)
    }

    private func selectionState(selected: Int, total: Int) -> Bool? {
        if total == 0 || selected == 0 { return false }
        return selected == total ? true : nil
    }

    private var table: some View {
        Table(vm.visibleItems, selection: Binding(get: { vm.inspectedID }, set: { vm.inspect($0) }), sortOrder: $vm.sortOrder) {
            TableColumn("") { item in
                SelectionCheckbox(isOn: vm.selectedIDs.contains(item.id)) { vm.setSelected(item, $0) }
            }
            .width(22)
            TableColumn("Name", value: \.name) { item in
                HStack(spacing: 8) {
                    FileIconView(url: item.url, size: 18)
                    Text(item.name).lineLimit(1)
                    if item.isInUse {
                        Image(systemName: "bolt.circle.fill").foregroundStyle(Theme.warning).help("The owning app is running")
                    }
                }
            }
            .width(min: 180, ideal: 240)
            TableColumn("Category", value: \.categoryTitle) { item in
                Text(item.category.title).foregroundStyle(.secondary)
            }
            .width(min: 110, ideal: 140)
            TableColumn("Location", value: \.location) { item in
                Text(item.location).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            .width(min: 120, ideal: 200)
            TableColumn("Modified", value: \.sortDate) { item in
                Text(item.modified.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "—").foregroundStyle(.secondary)
            }
            .width(min: 90, ideal: 110)
            TableColumn("Size", value: \.size) { item in
                Text(item.size.formattedBytes).monospacedDigit()
            }
            .width(min: 70, ideal: 90)
        }
        .contextMenu(forSelectionType: URL.self) { ids in
            Button("Reveal in Finder") { FinderActions.reveal(Array(ids)) }
            Button("Select") { ids.forEach { vm.selectedIDs.insert($0) } }
            Button("Deselect") { ids.forEach { vm.selectedIDs.remove($0) } }
            Button("Show Details") { vm.inspect(ids.first) }
        } primaryAction: { ids in
            vm.inspect(ids.first)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.smallCorner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.smallCorner, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
    }
}

private struct CategoryRow: View {
    let title: String
    let symbol: String
    let colors: [Color]
    let size: Int64
    let count: Int
    let isActive: Bool
    /// true = all, false = none, nil = some.
    let selectionState: Bool?
    let onTap: () -> Void
    let onToggle: (Bool) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button { onToggle(selectionState != true) } label: {
                Image(systemName: selectionState == true ? "checkmark.square.fill" : selectionState == nil ? "minus.square.fill" : "square")
                    .foregroundStyle(selectionState == false ? Color.secondary : Theme.blue)
                    .font(.system(size: 15))
            }
            .buttonStyle(.plain)
            .disabled(count == 0)
            .help("Select or deselect this category")

            Button(action: onTap) {
                HStack(spacing: 10) {
                    GradientIcon(symbol: symbol, colors: colors, size: 26)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title).font(.callout.weight(.medium)).lineLimit(1)
                        Text("\(count.formattedCount) items").font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Text(size.formattedBytes).font(.caption.weight(.semibold)).monospacedDigit()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isActive ? Theme.blue.opacity(0.13) : .clear))
    }
}

private struct JunkInspector: View {
    let item: JunkItem?
    let isSelected: Bool
    let setSelected: (JunkItem, Bool) -> Void

    var body: some View {
        if let item {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        FileIconView(url: item.url, size: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).font(.sectionTitle).lineLimit(2)
                            Text(item.size.formattedBytes).font(.metricSmall).monospacedDigit()
                        }
                    }
                    if item.isInUse {
                        Label("The app that owns this cache is running. Quit it first for best results.", systemImage: "bolt.circle.fill")
                            .font(.caption).foregroundStyle(Theme.warning)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        DetailRow(label: "Category", value: item.category.title)
                        DetailRow(label: "Files", value: item.fileCount.formattedCount)
                        DetailRow(label: "Modified", value: item.modified?.shortDisplay ?? "Unknown")
                        DetailRow(label: "Path", value: item.url.abbreviatedPath, selectable: true)
                    }
                    Text(item.category.explanation).font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button("Reveal in Finder") { FinderActions.reveal([item.url]) }.buttonStyle(SecondaryButtonStyle())
                        Button(isSelected ? "Deselect" : "Select") { setSelected(item, !isSelected) }.buttonStyle(SecondaryButtonStyle())
                    }
                }
                .padding(18)
            }
        } else {
            Text("Select an item to see its details.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
