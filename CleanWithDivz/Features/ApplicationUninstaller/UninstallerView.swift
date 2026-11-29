import SwiftUI

struct UninstallerView: View {
    @Bindable var vm: UninstallerViewModel

    var body: some View {
        ZStack {
            FeatureBackground(tint: SidebarItem.uninstaller.tint)
            content.animation(.easeInOut(duration: 0.25), value: vm.phase)
        }
        .onAppear(perform: vm.discoverIfNeeded)
        .alert("Quit \(vm.pendingQuit?.name ?? "the app")?", isPresented: Binding(
            get: { vm.pendingQuit != nil }, set: { if !$0 { vm.pendingQuit = nil } }
        ), presenting: vm.pendingQuit) { app in
            Button("Quit and Continue") { vm.quitAndContinue(app) }
            Button("Cancel", role: .cancel) { vm.pendingQuit = nil }
        } message: { app in
            Text("\(app.name) is running. It will be asked to quit normally so you can save any unsaved work.")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch vm.phase {
        case .idle, .loading:
            LoadingStateView(title: "Finding installed applications…", snapshot: vm.progress,
                             colors: SidebarItem.uninstaller.colors, onCancel: vm.phase == .loading ? { vm.cancelDiscovery() } as () -> Void : nil)
        case .failed(let message):
            ErrorStateView(title: "Couldn't list applications", message: message, retry: vm.discover)
        case .loaded:
            HStack(spacing: 0) {
                appBrowser
                Divider()
                Group {
                    if let app = vm.selectedApp {
                        AppDetailView(vm: vm, app: app)
                    } else {
                        EmptyStateView(symbol: "hand.point.left.fill", colors: SidebarItem.uninstaller.colors,
                                       title: "Select an app", message: "Choose an application to see its details and related files.")
                    }
                }
                .frame(width: 390)
            }
        }
    }

    private var appBrowser: some View {
        VStack(spacing: 0) {
            FeatureHeader(item: .uninstaller, title: "Applications",
                          subtitle: "\(vm.apps.count.formattedCount) apps · \(vm.totalSize.formattedBytes)") {
                Button(action: vm.discover) { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(SecondaryButtonStyle()).help("Refresh the list")
            }
            HStack {
                SearchBar(text: $vm.search, prompt: "Search apps", width: 200)
                FilterMenu(title: "Filter", options: UninstallerViewModel.AppFilter.allCases, selection: $vm.filter,
                           label: \.title, allTitle: "All Apps")
                SortMenu(options: UninstallerViewModel.AppSort.allCases, selection: $vm.sort, label: \.title)
                Spacer()
                Picker("Layout", selection: $vm.layout) {
                    Image(systemName: "square.grid.2x2").tag(UninstallerViewModel.Layout.grid)
                    Image(systemName: "list.bullet").tag(UninstallerViewModel.Layout.list)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 80)
            }
            .padding(.horizontal, Theme.pagePadding)
            .padding(.bottom, 12)

            let apps = vm.visibleApps
            if apps.isEmpty {
                EmptyStateView(symbol: "magnifyingglass", colors: SidebarItem.uninstaller.colors,
                               title: "No apps found", message: "Try a different search or filter.")
            } else if vm.layout == .grid {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 132, maximum: 170), spacing: 14)], spacing: 14) {
                        ForEach(apps) { app in
                            AppGridItem(app: app, isSelected: vm.selectedAppID == app.id)
                                .onTapGesture { vm.select(app) }
                                .contextMenu { appMenu(app) }
                        }
                    }
                    .padding(.horizontal, Theme.pagePadding)
                    .padding(.bottom, 20)
                }
            } else {
                List(apps, selection: Binding(get: { vm.selectedAppID }, set: { id in vm.select(apps.first { $0.id == id }) })) { app in
                    AppListRow(app: app, support: vm.supportSizes[app.id])
                        .tag(app.id)
                        .contextMenu { appMenu(app) }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .scrollContentBackground(.hidden)
                .padding(.horizontal, Theme.pagePadding - 8)
            }
        }
    }

    @ViewBuilder
    private func appMenu(_ app: InstalledApp) -> some View {
        Button("Show Details") { vm.select(app) }
        Button("Reveal in Finder") { vm.reveal(app) }
    }
}

private struct AppGridItem: View {
    let app: InstalledApp
    let isSelected: Bool
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 8) {
            FileIconView(url: app.url, size: 60)
                .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
            Text(app.name).font(.callout.weight(.medium)).lineLimit(1)
            Text(app.size.formattedBytes).font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isSelected ? Theme.purple.opacity(0.16) : Color.primary.opacity(hovering ? 0.06 : 0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isSelected ? Theme.purple.opacity(0.6) : .clear, lineWidth: 1.5)
        )
        .overlay(alignment: .topTrailing) {
            if app.isSystemProtected {
                Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary).padding(8)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

private struct AppListRow: View {
    let app: InstalledApp
    let support: Int64?

    var body: some View {
        HStack(spacing: 10) {
            FileIconView(url: app.url, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(app.name).font(.callout.weight(.medium))
                    if app.isSystemProtected { Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary) }
                }
                Text([app.developer, app.version.map { "v\($0)" }].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if let support, support > 0 {
                Text("+\(support.formattedBytes) data").font(.caption).foregroundStyle(.secondary)
            }
            Text(app.size.formattedBytes).monospacedDigit().frame(width: 80, alignment: .trailing)
        }
        .padding(.vertical, 3)
    }
}
