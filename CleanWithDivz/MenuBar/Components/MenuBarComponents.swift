import AppKit
import SwiftUI

/// Dashboard theme: the menu bar panel keeps its own dark purple look in both system appearances.
enum MenuTheme {
    static let accent = Color(red: 0.42, green: 0.87, blue: 1.0)
    static let accentBlue = Color(red: 0.52, green: 0.68, blue: 1.0)
    static let good = Color(red: 0.36, green: 0.89, blue: 0.56)
    static let warning = Color(red: 1.0, green: 0.71, blue: 0.30)
    static let critical = Color(red: 1.0, green: 0.42, blue: 0.45)
    static let secondary = Color.white.opacity(0.62)
    static let tertiary = Color.white.opacity(0.42)

    static let background = LinearGradient(
        colors: [Color(red: 0.31, green: 0.17, blue: 0.53), Color(red: 0.19, green: 0.11, blue: 0.38),
                 Color(red: 0.11, green: 0.07, blue: 0.25)],
        startPoint: .top, endPoint: .bottom)
    static let accentGradient = LinearGradient(colors: [accent, accentBlue], startPoint: .leading, endPoint: .trailing)

    static func color(for status: MacHealthStatus) -> Color {
        switch status {
        case .good: good
        case .attention: warning
        case .critical: critical
        }
    }
}

/// Translucent rounded card. When `action` is set the whole card is clickable with a hover highlight.
struct MenuCard<Content: View>: View {
    var help: String?
    var action: (() -> Void)?
    @ViewBuilder var content: Content
    @State private var hovering = false

    var body: some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(hovering && action != nil ? 0.115 : 0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.white.opacity(hovering && action != nil ? 0.18 : 0.10), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onHover { hovering = $0 }
            .onTapGesture { action?() }
            .animation(.easeOut(duration: 0.15), value: hovering)
            .help(help ?? "")
    }
}

struct CardTitle: View {
    let symbol: String
    let title: String
    var tint: Color = MenuTheme.accent

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(Circle().fill(tint.opacity(0.16)))
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

/// Small capsule action ("Free Up", "Test Speed").
struct PillButton: View {
    let title: String
    var systemImage: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let systemImage { Image(systemName: systemImage).font(.system(size: 10, weight: .bold)) }
                Text(title).font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(Capsule().fill(Color.white.opacity(hovering ? 0.24 : 0.14)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.16)))
            .contentShape(Capsule())
        }
        .buttonStyle(MenuPressStyle())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

struct MenuPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct MenuProgressBar: View {
    let value: Double
    var tint: AnyShapeStyle = AnyShapeStyle(MenuTheme.accentGradient)

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule().fill(tint).frame(width: max(4, geo.size.width * min(max(value, 0), 1)))
            }
        }
        .frame(height: 5)
        .animation(.easeOut(duration: 0.5), value: value)
    }
}

struct MenuRing: View {
    let value: Double
    var lineWidth: CGFloat = 5

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.12), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(value, 0), 1))
                .stroke(AngularGradient(colors: [MenuTheme.accentBlue, MenuTheme.accent, MenuTheme.accentBlue], center: .center),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.5), value: value)
        }
    }
}

enum MenuFormat {
    static func bytes(_ value: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: value), countStyle: .memory)
    }

    private static let rateFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowsNonnumericFormatting = false
        return formatter
    }()

    static func rate(_ bytesPerSecond: Double?) -> String {
        guard let bytesPerSecond else { return "—" }
        return rateFormatter.string(fromByteCount: Int64(bytesPerSecond.rounded())) + "/s"
    }

    static func mbps(_ value: Double) -> String {
        value >= 100 ? String(format: "%.0f Mbps", value) : String(format: "%.1f Mbps", value)
    }

    static func minutes(_ total: Int) -> String {
        let hours = total / 60, minutes = total % 60
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }
}

/// Reports whether the hosting window is visible so monitoring can pause when the panel closes.
struct WindowVisibilityObserver: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ nsView: ObserverView, context: Context) {
        nsView.onChange = onChange
    }

    final class ObserverView: NSView {
        var onChange: ((Bool) -> Void)?
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { onChange?(false); return }
            let center = NotificationCenter.default
            observers.append(center.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window,
                                                queue: .main) { [weak self] _ in self?.report() })
            observers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: window,
                                                queue: .main) { [weak self] _ in self?.onChange?(false) })
            report()
        }

        private func report() {
            guard let window else { return }
            onChange?(window.isVisible && window.occlusionState.contains(.visible))
        }

        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }
}
