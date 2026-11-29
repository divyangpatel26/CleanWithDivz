import SwiftUI

struct LargeFilesView: View {
    @Bindable var vm: LargeFilesViewModel
    @State private var scopeExpanded = true

    var body: some View {
        ZStack {
            FeatureBackground(tint: SidebarItem.largeFiles.tint)
            VStack(spacing: 0) {
                FeatureHeader(item: .largeFiles, title: "Large Files", subtitle: headerSubtitle) {
                    if vm.phase == .scanning {
                        Button("Stop", action: vm.cancelScan).buttonStyle(SecondaryButtonStyle())
                    } else {
                        Button(vm.phase == .results ? "Rescan" : "Scan", systemImage: "magnifyingglass", action: vm.scan)
                            .buttonStyle(PrimaryButtonStyle(colors: SidebarItem.largeFiles.colors))
                            .keyboardShortcut(.defaultAction)
                    }
                }
                ScopeCard(vm: vm, expanded: $scopeExpanded)
                    .padding(.horizontal, Theme.pagePadding)
                    .padding(.bottom, 12)
                content
            }
            .animation(.easeInOut(duration: 0.25), value: vm.phase)
        }
        .toolbar {
            ToolbarItem {
                Button { vm.showInspector.toggle() } label: { Label("Preview", systemImage: "sidebar.right") }
                    .disabled(vm.phase != .results)
                    .help("Show file preview")
            }
        }
        .inspector(isPresented: $vm.showInspector) {
            LargeFileInspector(file: vm.inspectedFile, isSelected: vm.inspectedFile.map { vm.selectedIDs.contains($0.id) } ?? false,
                               setSelected: vm.setSelected)
                .inspectorColumnWidth(min: 260, ideal: 300, max: 380)
        }
        .onChange(of: vm.phase) { _, phase in
            if phase == .results { withAnimation { scopeExpanded = false } }
        }
    }

    private var headerSubtitle: String {
        switch vm.phase {
        case .results: "\(vm.visibleResults.count.formattedCount) files · \(vm.visibleSize.formattedBytes) larger than \(vm.thresholdBytes.formattedBytes)"
        default: "Find files larger than \(vm.thresholdBytes.formattedBytes) in the folders you choose"
        }
    }

    @ViewBuilder
    private var content: some View {
        switch vm.phase {
        case .idle:
            EmptyStateView(symbol: SidebarItem.largeFiles.symbol, colors: SidebarItem.largeFiles.colors,
                           title: "Find what's taking up space",
                           message: "Choose folders and a minimum size, then scan. Files are never selected or removed automatically.",
                           actionTitle: "Scan for Large Files", action: vm.scan)
        case .scanning:
            LoadingStateView(title: "Searching for large files…", snapshot: vm.progress,
                             colors: SidebarItem.largeFiles.colors, onCancel: vm.cancelScan)
        case .failed(let message):
            ErrorStateView(title: "The scan couldn't finish", message: message, retry: vm.scan)
        case .results:
            results
        }
    }

    private var results: some View {
        VStack(spacing: 0) {
            HStack {
                SearchBar(text: $vm.searchText, prompt: "Search files")
                FilterMenu(title: "File Type", options: vm.availableKinds, selection: $vm.kindFilter, label: \.title, allTitle: "All Types")
                Spacer()
                if vm.needsRescanForThreshold {
                    Label("Rescan to include smaller files", systemImage: "arrow.clockwise.circle")
                        .font(.caption).foregroundStyle(Theme.warning)
                }
                SortMenu(options: LargeFilesViewModel.SortField.allCases, selection: $vm.sortField, label: \.title)
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.bottom, 10)

            if vm.visibleResults.isEmpty {
                SuccessStateView(title: "No large files found",
                                 message: vm.results.isEmpty
                                    ? "Nothing in the selected folders is larger than \(vm.thresholdBytes.formattedBytes)."
                                    : "No files match your search or filter.")
            } else {
                table
                    .padding(.horizontal, Theme.pagePadding)
                    .padding(.bottom, 16)
            }

            SelectionActionBar(selectedCount: vm.selectedFiles.count, selectedSize: vm.selectedSize,
                               totalCount: vm.visibleResults.count,
                               onSelectAll: vm.selectAllVisible, onDeselectAll: vm.deselectAll) {
                Button("Reveal") { vm.reveal(Set(vm.selectedFiles.map(\.id))) }
                    .buttonStyle(SecondaryButtonStyle()).disabled(vm.selectedFiles.isEmpty)
                Button("Open") { vm.open(Set(vm.selectedFiles.map(\.id))) }
                    .buttonStyle(SecondaryButtonStyle()).disabled(vm.selectedFiles.count != 1)
                Button("Move to Trash", systemImage: "trash", action: vm.requestTrash)
                    .buttonStyle(PrimaryButtonStyle(colors: Theme.dangerColors, large: true))
                    .disabled(vm.selectedFiles.isEmpty)
            }
        }
    }

    private var table: some View {
        Table(vm.visibleResults, selection: Binding(get: { vm.inspectedID }, set: { vm.inspect($0) }), sortOrder: $vm.sortOrder) {
            TableColumn("") { file in
                SelectionCheckbox(isOn: vm.selectedIDs.contains(file.id)) { vm.setSelected(file, $0) }
            }
            .width(22)
            TableColumn("Name", value: \.name) { file in
                HStack(spacing: 8) {
                    FileIconView(url: file.url, size: 18)
                    Text(file.name).lineLimit(1).truncationMode(.middle)
                }
            }
            .width(min: 180, ideal: 260)
            TableColumn("Type", value: \.kindTitle) { file in
                Label(file.kind.title, systemImage: file.kind.symbol).foregroundStyle(file.kind.color).labelStyle(.titleAndIcon)
            }
            .width(min: 90, ideal: 110)
            TableColumn("Location", value: \.location) { file in
                Text(file.location).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            .width(min: 120, ideal: 220)
            TableColumn("Modified", value: \.sortDate) { file in
                Text(file.modified.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "—").foregroundStyle(.secondary)
            }
            .width(min: 90, ideal: 110)
            TableColumn("Size", value: \.size) { file in
                Text(file.size.formattedBytes).monospacedDigit().fontWeight(.medium)
            }
            .width(min: 70, ideal: 90)
        }
        .contextMenu(forSelectionType: URL.self) { ids in
            Button("Open") { vm.open(ids) }
            Button("Reveal in Finder") { vm.reveal(ids) }
            Divider()
            Button("Select") { vm.selectedIDs.formUnion(ids) }
            Button("Deselect") { vm.selectedIDs.subtract(ids) }
        } primaryAction: { ids in
            vm.open(ids)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.smallCorner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.smallCorner, style: .continuous).strokeBorder(Color.primary.opacity(0.07)))
    }
}

private struct ScopeCard: View {
    @Bindable var vm: LargeFilesViewModel
    @Binding var expanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.snappy) { expanded.toggle() }
            } label: {
                HStack {
                    Image(systemName: "scope").foregroundStyle(Theme.blue)
                    Text("Scan Scope").font(.sectionTitle)
                    Text("\(vm.roots.count) folder\(vm.roots.count == 1 ? "" : "s") · \(vm.exclusionURLs.count) excluded · ≥ \(vm.thresholdBytes.formattedBytes)")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "chevron.down").rotationEffect(.degrees(expanded ? 0 : -90)).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                VStack(alignment: .leading, spacing: 12) {
                    section("Scan these folders") {
                        ForEach(vm.settings.largeFileScanLocations, id: \.self) { path in
                            PathChip(path: path, onRemove: { vm.removeRoot(path) })
                        }
                        Button("Add Folders…", systemImage: "plus", action: vm.addRoots).buttonStyle(SecondaryButtonStyle())
                        Button("Entire Home Folder", action: vm.scanEntireHome).buttonStyle(.link)
                    }
                    section("Exclude") {
                        ForEach(vm.settings.excludedFolders, id: \.self) { path in
                            PathChip(path: path, symbol: "nosign", tint: .secondary, onRemove: { vm.removeExclusion(path) })
                        }
                        Button("Exclude Folder…", systemImage: "minus.circle", action: vm.addExclusions).buttonStyle(SecondaryButtonStyle())
                    }
                    HStack(spacing: 12) {
                        Text("Larger than").font(.callout).foregroundStyle(.secondary).frame(width: 120, alignment: .leading)
                        Picker("Larger than", selection: $vm.threshold) {
                            ForEach(SizeThreshold.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 380)
                        if vm.threshold == .custom {
                            TextField("MB", value: $vm.customMegabytes, format: .number)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 80)
                            Text("MB").foregroundStyle(.secondary)
                        }
                    }
                    Toggle("Include hidden files", isOn: Bindable(vm.settings).includeHiddenFiles)
                        .toggleStyle(.checkbox).font(.callout)
                        .padding(.leading, 132)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .card(padding: 14)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title).font(.callout).foregroundStyle(.secondary).frame(width: 120, alignment: .leading).padding(.top, 5)
            FlowLayout(spacing: 8) { content() }
        }
    }
}

private struct LargeFileInspector: View {
    let file: LargeFile?
    let isSelected: Bool
    let setSelected: (LargeFile, Bool) -> Void

    var body: some View {
        if let file {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    FileThumbnailView(url: file.url)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(file.name).font(.sectionTitle).lineLimit(3).textSelection(.enabled)
                        Text(file.size.formattedBytes).font(.metric).monospacedDigit()
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        DetailRow(label: "Type", value: file.isPackage ? "\(file.kind.title) (package)" : file.kind.title)
                        DetailRow(label: "Modified", value: file.modified?.shortDisplay ?? "Unknown")
                        DetailRow(label: "Path", value: file.url.abbreviatedPath, selectable: true)
                    }
                    HStack {
                        Button("Open") { FinderActions.open(file.url) }.buttonStyle(SecondaryButtonStyle())
                        Button("Reveal") { FinderActions.reveal([file.url]) }.buttonStyle(SecondaryButtonStyle())
                        Button(isSelected ? "Deselect" : "Select") { setSelected(file, !isSelected) }.buttonStyle(SecondaryButtonStyle())
                    }
                }
                .padding(18)
            }
        } else {
            Text("Select a file to preview it.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
