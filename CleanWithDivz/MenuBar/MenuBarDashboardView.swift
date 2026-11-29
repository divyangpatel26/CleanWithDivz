import AppKit
import SwiftUI

/// The floating dashboard shown from the menu bar icon.
struct MenuBarDashboardView: View {
    @Environment(AppState.self) private var app
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss

    private var vm: MenuBarViewModel { app.menuBar }
    static let width: CGFloat = 384
    private let rowHeight: CGFloat = 138

    var body: some View {
        VStack(spacing: 12) {
            MacHealthHeader(vm: vm)
            ProtectionCard(security: vm.security)
            Group {
                if vm.showMemoryPanel {
                    MemoryDetailPanel(vm: vm)
                        .frame(height: rowHeight * 3 + 20)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                } else {
                    grid.transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.3), value: vm.showMemoryPanel)
            Divider().overlay(Color.white.opacity(0.08))
            DashboardFooter(onOpenApp: { openMain(nil) },
                            onShowDashboard: { openMain(.smartScan) },
                            onSettings: showSettings,
                            onQuit: { AppLifecycle.shared.quit() })
        }
        .padding(14)
        .frame(width: Self.width)
        .background(
            ZStack {
                MenuTheme.background
                RadialGradient(colors: [MenuTheme.accent.opacity(0.16), .clear], center: .topTrailing, startRadius: 4, endRadius: 260)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .environment(\.colorScheme, .dark)
        .background(WindowVisibilityObserver { visible in visible ? vm.start() : vm.stop() })
        .onAppear { vm.start() }
        .onDisappear { vm.stop() }
    }

    private var grid: some View {
        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow {
                StorageCard(disk: vm.disk, onFreeUp: freeUpStorage, onOpen: { openMain(.storageAnalyzer) })
                MemoryCard(memory: vm.memory) { withAnimation(.snappy) { vm.showMemoryPanel = true } }
            }
            .frame(height: rowHeight)
            GridRow {
                BatteryCard(battery: vm.battery, checked: vm.batteryChecked)
                CPUCard(cpu: vm.cpu)
            }
            .frame(height: rowHeight)
            GridRow {
                WiFiCard(wifi: vm.wifi, throughput: vm.throughput, speedTest: vm.speedTest,
                         onTest: vm.startSpeedTest, onCancel: vm.cancelSpeedTest, onDismissResult: vm.dismissSpeedTestResult)
                ConnectedDevicesCard(snapshot: vm.bluetooth)
            }
            .frame(height: rowHeight)
        }
    }

    // MARK: Navigation into the existing app

    private func openMain(_ item: SidebarItem?) {
        if let item { app.select(item) }
        AppLifecycle.shared.openMainWindow = { openWindow(id: "main") }
        AppLifecycle.shared.showMainWindow()
        dismiss()
    }

    /// "Free Up" on the disk card: open System Junk and start a scan unless results are already there.
    private func freeUpStorage() {
        openMain(.systemJunk)
        switch app.junk.phase {
        case .idle, .failed: app.junk.scan()
        case .scanning, .results: break
        }
    }

    private func showSettings() {
        dismiss()
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate()
        openSettings()
    }
}
