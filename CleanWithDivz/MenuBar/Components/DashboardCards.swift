import SwiftUI

struct MacHealthHeader: View {
    let vm: MenuBarViewModel

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("Mac Health:").foregroundStyle(.white)
                    if vm.hasHealth {
                        Text(vm.health.title).foregroundStyle(MenuTheme.color(for: vm.health))
                            .contentTransition(.opacity)
                    } else {
                        Text("Checking…").foregroundStyle(MenuTheme.secondary)
                    }
                }
                .font(.system(size: 19, weight: .bold, design: .rounded))
                Text(vm.modelName)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(MenuTheme.secondary)
                    .lineLimit(1)
                if let reason = vm.healthReasons.first {
                    Label(reason, systemImage: "exclamationmark.circle.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(MenuTheme.color(for: vm.health))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            ZStack {
                Circle().fill(MenuTheme.accent.opacity(0.18)).frame(width: 74, height: 74).blur(radius: 14)
                Image(systemName: vm.modelSymbol)
                    .font(.system(size: 46, weight: .thin))
                    .foregroundStyle(LinearGradient(colors: [.white, MenuTheme.accent], startPoint: .top, endPoint: .bottom))
                Circle()
                    .fill(MenuTheme.color(for: vm.health))
                    .frame(width: 13, height: 13)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 2))
                    .offset(x: 26, y: 18)
                    .opacity(vm.hasHealth ? 1 : 0)
            }
            .frame(width: 84, height: 64)
        }
        .padding(.horizontal, 4)
        .help(vm.healthReasons.isEmpty ? "Disk space, memory pressure, temperature, battery and macOS protection all look fine."
                                       : vm.healthReasons.joined(separator: "\n"))
    }
}

struct ProtectionCard: View {
    let security: SecurityStatus?

    private var state: (symbol: String, color: Color, title: String, detail: String) {
        guard let security else {
            return ("shield", MenuTheme.secondary, "Checking security status…", "Reading macOS protection details")
        }
        guard let version = security.xprotectVersion else {
            return ("exclamationmark.shield.fill", MenuTheme.warning, "Attention Required", "XProtect definitions weren't found")
        }
        let updated = security.xprotectUpdated.map { "updated \($0.formatted(.relative(presentation: .named)))" } ?? ""
        if security.definitionsAreCurrent == false {
            return ("exclamationmark.shield.fill", MenuTheme.warning, "Attention Required",
                    "XProtect \(version) is out of date — \(updated). Check Software Update.")
        }
        return ("checkmark.shield.fill", MenuTheme.good, "Protection Active", "macOS XProtect \(version) · \(updated)")
    }

    var body: some View {
        let state = state
        MenuCard(help: "Shows Apple's built-in malware protection (XProtect) as reported by macOS. CleanWithDivz doesn't include its own malware scanner.") {
            HStack(spacing: 12) {
                Image(systemName: state.symbol)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(state.color)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(state.color.opacity(0.16)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    Text(state.detail).font(.system(size: 11.5)).foregroundStyle(MenuTheme.secondary).lineLimit(1)
                    Text("Built-in macOS protection · monitored by macOS")
                        .font(.system(size: 10.5)).foregroundStyle(MenuTheme.tertiary)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 74)
    }
}

struct StorageCard: View {
    let disk: DiskInfo?
    let onFreeUp: () -> Void
    let onOpen: () -> Void

    var body: some View {
        MenuCard(help: "Open Storage Analyzer", action: onOpen) {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(symbol: "internaldrive.fill", title: disk?.name ?? "Macintosh HD")
                if let disk {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Available: \(disk.available.formattedBytes)")
                            .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
                        Text("of \(disk.total.formattedBytes) · \(Int((disk.usedFraction * 100).rounded()))% used")
                            .font(.system(size: 11)).foregroundStyle(MenuTheme.secondary)
                    }
                    MenuProgressBar(value: disk.usedFraction,
                                    tint: disk.usedFraction > 0.9 ? AnyShapeStyle(MenuTheme.critical) : AnyShapeStyle(MenuTheme.accentGradient))
                } else {
                    Text("Reading disk…").font(.system(size: 12)).foregroundStyle(MenuTheme.secondary)
                }
                Spacer(minLength: 0)
                PillButton(title: "Free Up", action: onFreeUp)
            }
        }
    }
}

struct MemoryCard: View {
    let memory: MemoryReading?
    let onFreeUp: () -> Void

    var body: some View {
        MenuCard {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(symbol: "memorychip.fill", title: "Memory")
                if let memory {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Pressure: \(memory.pressurePercent.map { "\($0)%" } ?? "—")")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(memory.pressureLevel == .critical ? MenuTheme.critical
                                             : memory.pressureLevel == .warning ? MenuTheme.warning : .white)
                        Text("\(MenuFormat.bytes(memory.used)) used · \(MenuFormat.bytes(memory.available)) free")
                            .font(.system(size: 11)).foregroundStyle(MenuTheme.secondary).lineLimit(1)
                    }
                    MenuProgressBar(value: memory.usedFraction)
                } else {
                    Text("Reading memory…").font(.system(size: 12)).foregroundStyle(MenuTheme.secondary)
                }
                Spacer(minLength: 0)
                PillButton(title: "Free Up", action: onFreeUp)
            }
        }
    }
}

struct BatteryCard: View {
    let battery: BatteryReading?
    let checked: Bool

    private var symbol: String {
        guard let battery else { return "powerplug.fill" }
        if battery.state == .charging { return "battery.100.bolt" }
        switch battery.percentage {
        case 88...: return "battery.100"
        case 63..<88: return "battery.75"
        case 38..<63: return "battery.50"
        case 13..<38: return "battery.25"
        default: return "battery.0"
        }
    }

    private var status: String {
        guard let battery else { return checked ? "No battery · running on power adapter" : "Reading battery…" }
        switch battery.state {
        case .charging: return battery.minutesToFull.map { "Charging · \(MenuFormat.minutes($0)) to full" } ?? "Charging"
        case .charged: return "Fully charged · on power"
        case .pluggedInNotCharging: return "On power · not charging"
        case .discharging: return battery.minutesToEmpty.map { "\(MenuFormat.minutes($0)) remaining" } ?? "Calculating time remaining…"
        }
    }

    var body: some View {
        MenuCard {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(symbol: symbol, title: "Battery",
                          tint: (battery?.percentage ?? 100) <= 15 && battery?.state == .discharging ? MenuTheme.critical : MenuTheme.good)
                if let battery {
                    Text("\(battery.percentage)%")
                        .font(.system(size: 24, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        .contentTransition(.numericText())
                }
                Text(status).font(.system(size: 11)).foregroundStyle(MenuTheme.secondary).lineLimit(2)
                Spacer(minLength: 0)
                if let battery {
                    MenuProgressBar(value: Double(battery.percentage) / 100,
                                    tint: AnyShapeStyle(battery.percentage <= 15 ? MenuTheme.critical : MenuTheme.good))
                    if battery.lowPowerMode {
                        Text("Low Power Mode on").font(.system(size: 10)).foregroundStyle(MenuTheme.warning)
                    }
                }
            }
        }
    }
}

struct CPUCard: View {
    let cpu: CPUReading?

    private var thermal: (String, Color) {
        switch cpu?.thermalState {
        case .serious: ("Hot", MenuTheme.warning)
        case .critical: ("Overheating", MenuTheme.critical)
        case .fair: ("Warm", MenuTheme.accent)
        default: ("Normal", MenuTheme.good)
        }
    }

    var body: some View {
        MenuCard(help: "macOS has no supported API for reading the CPU temperature, so it isn't shown. Thermal state comes from ProcessInfo.") {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(symbol: "cpu.fill", title: "CPU")
                HStack(spacing: 10) {
                    ZStack {
                        MenuRing(value: cpu?.usage ?? 0)
                        Text(cpu?.usage.map { "\(Int(($0 * 100).rounded()))%" } ?? "—")
                            .font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(.white)
                            .contentTransition(.numericText())
                    }
                    .frame(width: 46, height: 46)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Load: \(cpu?.usage.map { "\(Int(($0 * 100).rounded()))%" } ?? "—")")
                            .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
                        Text("Thermal: \(thermal.0)").font(.system(size: 11)).foregroundStyle(thermal.1)
                        Text("\(cpu?.coreCount ?? ProcessInfo.processInfo.activeProcessorCount) cores")
                            .font(.system(size: 10.5)).foregroundStyle(MenuTheme.tertiary)
                    }
                }
                Spacer(minLength: 0)
                Text("Temperature: Unavailable").font(.system(size: 11)).foregroundStyle(MenuTheme.secondary)
            }
        }
    }
}

struct WiFiCard: View {
    let wifi: WiFiStatus?
    let throughput: NetworkThroughput?
    let speedTest: SpeedTestPhase
    let onTest: () -> Void
    let onCancel: () -> Void
    let onDismissResult: () -> Void

    private var title: String { wifi?.connection == .ethernet ? "Ethernet" : "Wi-Fi" }

    private var symbol: String {
        switch wifi?.connection {
        case .ethernet: "cable.connector"
        case .offline: "wifi.slash"
        case nil: "wifi"
        default: wifi?.wifiPoweredOn == false ? "wifi.slash" : "wifi"
        }
    }

    private var status: String {
        guard let wifi else { return "Checking connection…" }
        switch wifi.connection {
        case .offline: return wifi.wifiPoweredOn == false ? "Wi-Fi is off" : "Not connected"
        case .ethernet: return "Connected via Ethernet"
        case .other: return "Connected"
        case .wifi:
            if let name = wifi.networkName { return name }
            return wifi.signalQuality.map { "Connected · \($0) signal" } ?? "Connected"
        }
    }

    var body: some View {
        MenuCard {
            VStack(alignment: .leading, spacing: 7) {
                CardTitle(symbol: symbol, title: title, tint: wifi?.connection == .offline ? MenuTheme.warning : MenuTheme.accent)
                Text(status).font(.system(size: 11)).foregroundStyle(MenuTheme.secondary).lineLimit(1)
                switch speedTest {
                case .idle:
                    rates
                    Spacer(minLength: 0)
                    PillButton(title: "Test Speed", systemImage: "speedometer", action: onTest)
                        .disabled(wifi?.connection == .offline)
                case .latency, .download, .upload:
                    progressView
                case .finished(let result):
                    VStack(alignment: .leading, spacing: 2) {
                        resultRow("arrow.down", MenuFormat.mbps(result.downloadMbps))
                        resultRow("arrow.up", MenuFormat.mbps(result.uploadMbps))
                        Text("Ping \(Int(result.latencyMs.rounded())) ms").font(.system(size: 10.5)).foregroundStyle(MenuTheme.tertiary)
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 6) {
                        PillButton(title: "Again", systemImage: "arrow.clockwise", action: onTest)
                        PillButton(title: "Done", action: onDismissResult)
                    }
                case .failed(let message):
                    Text(message).font(.system(size: 10.5)).foregroundStyle(MenuTheme.warning).lineLimit(3)
                    Spacer(minLength: 0)
                    HStack(spacing: 6) {
                        PillButton(title: "Retry", systemImage: "arrow.clockwise", action: onTest)
                        PillButton(title: "Close", action: onDismissResult)
                    }
                }
            }
        }
        .help("Speed tests transfer test data with \(SpeedTestService.host). Nothing else is sent.")
    }

    private var rates: some View {
        VStack(alignment: .leading, spacing: 2) {
            resultRow("arrow.up", MenuFormat.rate(throughput?.bytesOutPerSecond))
            resultRow("arrow.down", MenuFormat.rate(throughput?.bytesInPerSecond))
        }
    }

    private func resultRow(_ symbol: String, _ value: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(MenuTheme.accent)
            Text(value).font(.system(size: 12.5, weight: .semibold).monospacedDigit()).foregroundStyle(.white)
                .contentTransition(.numericText())
        }
    }

    @ViewBuilder
    private var progressView: some View {
        let (label, progress, mbps): (String, Double, Double?) = {
            switch speedTest {
            case .download(let p, let m): return ("Download", p, m)
            case .upload(let p, let m): return ("Upload", p, m)
            default: return ("Measuring ping", 0, nil)
            }
        }()
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(MenuTheme.secondary)
            Text(mbps.map(MenuFormat.mbps) ?? "…").font(.system(size: 15, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white).contentTransition(.numericText())
            MenuProgressBar(value: progress)
        }
        Spacer(minLength: 0)
        PillButton(title: "Cancel", action: onCancel)
    }
}

struct ConnectedDevicesCard: View {
    let snapshot: BluetoothSnapshot?

    var body: some View {
        MenuCard(help: "Battery levels appear when macOS publishes them for a device.") {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(symbol: "headphones", title: "Connected Devices")
                if let snapshot {
                    if !snapshot.poweredOn {
                        Text("Bluetooth is off").font(.system(size: 11.5)).foregroundStyle(MenuTheme.secondary)
                    } else if snapshot.devices.isEmpty {
                        Text("No Bluetooth devices connected").font(.system(size: 11.5)).foregroundStyle(MenuTheme.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(snapshot.devices.prefix(3)) { device in
                                HStack(spacing: 6) {
                                    Image(systemName: device.symbol).font(.system(size: 12)).foregroundStyle(MenuTheme.accent)
                                        .frame(width: 16)
                                    Text(device.name).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                                    Spacer(minLength: 2)
                                    if let battery = device.batteryPercent {
                                        Text("\(battery)%").font(.system(size: 11, weight: .semibold).monospacedDigit())
                                            .foregroundStyle(battery <= 15 ? MenuTheme.critical : MenuTheme.secondary)
                                    }
                                }
                            }
                            if snapshot.devices.count > 3 {
                                Text("+\(snapshot.devices.count - 3) more").font(.system(size: 10.5)).foregroundStyle(MenuTheme.tertiary)
                            }
                        }
                    }
                } else {
                    Text("Checking Bluetooth…").font(.system(size: 11.5)).foregroundStyle(MenuTheme.secondary)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

/// Shown in place of the card grid after "Free Up" on the Memory card: honest guidance plus real actions.
struct MemoryDetailPanel: View {
    let vm: MenuBarViewModel

    var body: some View {
        MenuCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Button { withAnimation(.snappy) { vm.showMemoryPanel = false } } label: {
                        Image(systemName: "chevron.left").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 24, height: 24).background(Circle().fill(Color.white.opacity(0.12)))
                    }
                    .buttonStyle(MenuPressStyle())
                    CardTitle(symbol: "memorychip.fill", title: "Free Up Memory")
                    Spacer()
                }
                Text("macOS manages memory automatically and frees it when needed, so CleanWithDivz doesn't \"purge\" RAM. To free memory safely, quit apps you're not using:")
                    .font(.system(size: 11)).foregroundStyle(MenuTheme.secondary).fixedSize(horizontal: false, vertical: true)
                if vm.topApps.isEmpty {
                    Text("Reading app memory…").font(.system(size: 11.5)).foregroundStyle(MenuTheme.secondary)
                } else {
                    VStack(spacing: 6) {
                        ForEach(vm.topApps) { usage in
                            HStack(spacing: 8) {
                                if let url = usage.bundleURL { FileIconView(url: url, size: 20) }
                                Text(usage.name).font(.system(size: 12, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                                Spacer(minLength: 4)
                                Text(MenuFormat.bytes(usage.footprint)).font(.system(size: 11.5).monospacedDigit())
                                    .foregroundStyle(MenuTheme.secondary)
                                PillButton(title: "Quit") { vm.quit(usage) }
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
                HStack {
                    Text("Apps are asked to quit normally and can prompt you to save.")
                        .font(.system(size: 10)).foregroundStyle(MenuTheme.tertiary)
                    Spacer()
                    PillButton(title: "Activity Monitor", systemImage: "gauge.with.dots.needle.33percent", action: vm.openActivityMonitor)
                }
            }
        }
    }
}

struct DashboardFooter: View {
    let onOpenApp: () -> Void
    let onShowDashboard: () -> Void
    let onSettings: () -> Void
    let onQuit: () -> Void

    var body: some View {
        HStack {
            FooterIconButton(help: "Open CleanWithDivz", action: onOpenApp) {
                Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(width: 24, height: 24)
            }
            Spacer()
            Button(action: onShowDashboard) {
                Text("Show CleanWithDivz").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 6)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
            }
            .buttonStyle(MenuPressStyle())
            .help("Open the Smart Scan dashboard")
            Spacer()
            HStack(spacing: 2) {
                FooterIconButton(help: "Settings", action: onSettings) {
                    Image(systemName: "gearshape.fill").font(.system(size: 15)).foregroundStyle(MenuTheme.secondary)
                }
                FooterIconButton(help: "Quit CleanWithDivz", action: onQuit) {
                    Image(systemName: "power").font(.system(size: 14, weight: .semibold)).foregroundStyle(MenuTheme.secondary)
                }
            }
        }
        .padding(.horizontal, 6)
    }
}

private struct FooterIconButton<Label: View>: View {
    let help: String
    let action: () -> Void
    @ViewBuilder var label: Label
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            label.frame(width: 32, height: 32)
                .background(Circle().fill(Color.white.opacity(hovering ? 0.14 : 0)))
        }
        .buttonStyle(MenuPressStyle())
        .onHover { hovering = $0 }
        .help(help)
    }
}
