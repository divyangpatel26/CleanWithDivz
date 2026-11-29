import SwiftUI

struct SpaceLensCard: View {
    @Bindable var vm: StorageAnalyzerViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            toolbar
            if let level = vm.currentLevel, !vm.isLoadingLevel {
                FolderInfoBar(level: level)
                HStack(alignment: .top, spacing: 14) {
                    treemap
                    NodeList(vm: vm).frame(width: 310)
                }
            } else if let error = vm.levelError, !vm.isLoadingLevel {
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.largeTitle).foregroundStyle(Theme.warning)
                    Text("Couldn't analyze this folder").font(.sectionTitle)
                    Text(error).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Try Again", action: vm.refresh).buttonStyle(SecondaryButtonStyle())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                LensLoadingView(name: FileManager.default.displayName(atPath: vm.currentURL.path),
                                snapshot: vm.levelProgress, onBack: vm.canGoBack ? { vm.goBack() } as () -> Void : nil)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .card(padding: 16)
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            Button(action: vm.goBack) { Image(systemName: "chevron.left") }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(!vm.canGoBack)
                .keyboardShortcut("[", modifiers: .command)
                .help("Back to the previous folder")
            Text("Space Lens").font(.sectionTitle)
            breadcrumbs
            Spacer(minLength: 8)
            SearchBar(text: $vm.lensSearch, prompt: "Search this folder", width: 180)
            FilterMenu(title: "Type", options: FileKind.allCases, selection: $vm.lensKind, label: \.title, allTitle: "All Types")
            SortMenu(options: StorageAnalyzerViewModel.LensSort.allCases, selection: $vm.lensSort, label: \.title)
            Button(action: vm.chooseFolder) { Image(systemName: "folder.badge.plus") }
                .buttonStyle(SecondaryButtonStyle()).help("Analyze another folder or disk")
            Button(action: vm.refresh) { Image(systemName: "arrow.clockwise") }
                .buttonStyle(SecondaryButtonStyle()).help("Refresh").disabled(vm.isLoadingLevel)
            Button(action: vm.revealCurrent) { Image(systemName: "magnifyingglass.circle") }
                .buttonStyle(SecondaryButtonStyle()).help("Reveal in Finder")
        }
    }

    private var breadcrumbs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(Array(vm.pathStack.enumerated()), id: \.offset) { index, url in
                    if index > 0 { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary) }
                    Button(FileManager.default.displayName(atPath: url.path)) { vm.jump(to: index) }
                        .buttonStyle(.plain)
                        .font(.callout.weight(index == vm.pathStack.count - 1 ? .semibold : .regular))
                        .foregroundStyle(index == vm.pathStack.count - 1 ? .primary : .secondary)
                }
            }
        }
        .frame(maxWidth: 360)
    }

    @ViewBuilder
    private var treemap: some View {
        let nodes = vm.treemapNodes
        if nodes.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "folder").font(.largeTitle).foregroundStyle(.secondary)
                Text(vm.currentLevel?.children.isEmpty == true ? "This folder is empty." : "No items match your search or filter.")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            TreemapView(nodes: nodes, selectedID: vm.selectedNodeID,
                        onSelect: { vm.selectedNodeID = $0.id }, onOpen: vm.open)
                .frame(minHeight: 240)
        }
    }
}

/// Compact progress shown inside the Space Lens card while a folder is measured.
private struct LensLoadingView: View {
    let name: String
    let snapshot: ScanCounter.Snapshot
    var onBack: (() -> Void)?

    var body: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large)
            Text("Measuring \(name)…").font(.sectionTitle)
            Text("\(snapshot.files.formattedCount) files · \(snapshot.folders.formattedCount) folders · \(snapshot.bytes.formattedBytes)")
                .font(.callout).monospacedDigit().foregroundStyle(.secondary)
            Text(snapshot.currentPath.isEmpty ? " " : (snapshot.currentPath as NSString).abbreviatingWithTildeInPath)
                .font(.caption.monospaced()).foregroundStyle(.tertiary)
                .lineLimit(1).truncationMode(.middle).frame(maxWidth: 520)
            if let onBack { Button("Back", action: onBack).buttonStyle(SecondaryButtonStyle()) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct FolderInfoBar: View {
    let level: FolderLevel

    var body: some View {
        HStack(alignment: .center, spacing: 22) {
            FileIconView(url: level.url, size: 36)
            info("Folder", FileManager.default.displayName(atPath: level.url.path))
            info("Size", level.totalSize.formattedBytes)
            info("Files", level.fileCount.formattedCount)
            info("Subfolders", level.folderCount.formattedCount)
            info("Modified", level.modified.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "—")
            if level.unreadable > 0 {
                info("Unreadable", level.unreadable.formattedCount)
                    .help("Items macOS didn't allow CleanWithDivz to read. Grant Full Disk Access for complete results.")
            }
            Spacer(minLength: 8)
            KindBreakdownChart(breakdown: level.kindBreakdown).frame(width: 240)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Theme.smallCorner, style: .continuous).fill(Color.primary.opacity(0.035)))
    }

    private func info(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.semibold)).monospacedDigit().lineLimit(1)
        }
    }
}

private struct NodeList: View {
    @Bindable var vm: StorageAnalyzerViewModel

    var body: some View {
        let nodes = vm.visibleNodes
        let total = max(vm.currentLevel?.totalSize ?? 1, 1)
        List(selection: $vm.selectedNodeID) {
            ForEach(nodes) { node in
                HStack(spacing: 8) {
                    FileIconView(url: node.url, size: 20)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(node.name).lineLimit(1).truncationMode(.middle)
                        GeometryReader { geo in
                            Capsule().fill(node.dominantKind.color.opacity(0.75))
                                .frame(width: max(2, geo.size.width * CGFloat(Double(node.size) / Double(total))))
                        }
                        .frame(height: 4)
                    }
                    Spacer(minLength: 4)
                    Text(node.size.formattedBytes).font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(.secondary)
                    if node.isDirectory && !node.isSymlink {
                        Button { vm.open(node) } label: { Image(systemName: "chevron.right.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(Theme.blue).help("Open folder")
                    }
                }
                .tag(node.id)
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .background(RoundedRectangle(cornerRadius: Theme.smallCorner, style: .continuous).fill(Color.primary.opacity(0.03)))
        .contextMenu(forSelectionType: URL.self) { ids in
            if let id = ids.first, let node = nodes.first(where: { $0.id == id }), node.isDirectory {
                Button("Open") { vm.open(node) }
            }
            Button("Reveal in Finder") { FinderActions.reveal(Array(ids)) }
        } primaryAction: { ids in
            if let id = ids.first, let node = nodes.first(where: { $0.id == id }) { vm.open(node) }
        }
    }
}
