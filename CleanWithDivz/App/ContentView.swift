import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        @Bindable var removals = app.removals
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 220, ideal: 236, max: 270)
        } detail: {
            detail
                .id(app.selection)
                .transition(.opacity)
                .navigationTitle(app.selection.title)
                .navigationSubtitle(app.selection.subtitle)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        SettingsLink { Label("Settings", systemImage: "gearshape") }
                            .help("Settings (⌘,)")
                    }
                }
        }
        .overlay(alignment: .bottom) { ToastOverlay(toasts: app.toasts) }
        .sheet(item: $removals.active) { flow in RemovalSheet(flow: flow) }
    }

    @ViewBuilder
    private var detail: some View {
        switch app.selection {
        case .smartScan: SmartScanView(vm: app.smartScan)
        case .systemJunk: SystemJunkView(vm: app.junk)
        case .storageAnalyzer: StorageAnalyzerView(vm: app.storage)
        case .largeFiles: LargeFilesView(vm: app.largeFiles)
        case .uninstaller: UninstallerView(vm: app.uninstaller)
        }
    }
}
