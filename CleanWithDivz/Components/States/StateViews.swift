import SwiftUI

struct EmptyStateView: View {
    let symbol: String
    var colors: [Color] = Theme.brandColors
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle().fill(Theme.gradient(colors).opacity(0.15)).frame(width: 128, height: 128)
                GradientIcon(symbol: symbol, colors: colors, size: 78)
            }
            VStack(spacing: 6) {
                Text(title).font(.pageTitle)
                Text(message)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 440)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(PrimaryButtonStyle(colors: colors, large: true))
                    .padding(.top, 4)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
    }
}

/// Animated scanning indicator with live counters.
struct LoadingStateView: View {
    let title: String
    var snapshot: ScanCounter.Snapshot?
    var colors: [Color] = Theme.brandColors
    var onCancel: (() -> Void)?
    @State private var spin = false

    var body: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.07), lineWidth: 10).frame(width: 110, height: 110)
                Circle()
                    .trim(from: 0, to: 0.3)
                    .stroke(AngularGradient(colors: colors.map { $0.opacity(0.2) } + colors, center: .center),
                            style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .frame(width: 110, height: 110)
                    .rotationEffect(.degrees(spin ? 360 : 0))
                Image(systemName: "magnifyingglass").font(.system(size: 30, weight: .semibold)).foregroundStyle(Theme.gradient(colors))
            }
            .onAppear { withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { spin = true } }

            Text(title).font(.pageTitle)
            if let snapshot {
                HStack(spacing: 26) {
                    counter("Files", snapshot.files.formattedCount)
                    counter("Folders", snapshot.folders.formattedCount)
                    counter("Measured", snapshot.bytes.formattedBytes)
                }
                Text(snapshot.currentPath.isEmpty ? " " : (snapshot.currentPath as NSString).abbreviatingWithTildeInPath)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 520)
            }
            if let onCancel {
                Button("Stop", action: onCancel).buttonStyle(SecondaryButtonStyle()).keyboardShortcut(.cancelAction)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .transition(.opacity)
    }

    private func counter(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.metricSmall).monospacedDigit().contentTransition(.numericText())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct ErrorStateView: View {
    let title: String
    let message: String
    var retry: (() -> Void)?

    var body: some View {
        EmptyStateView(symbol: "exclamationmark.triangle.fill", colors: [Theme.warning, Theme.danger],
                       title: title, message: message, actionTitle: retry == nil ? nil : "Try Again", action: retry)
    }
}

struct SuccessStateView: View {
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        EmptyStateView(symbol: "checkmark", colors: [Theme.teal, Theme.success],
                       title: title, message: message, actionTitle: actionTitle, action: action)
    }
}

/// Banner shown when Full Disk Access hasn't been granted.
struct FullDiskAccessBanner: View {
    let onOpenSettings: () -> Void
    let onRecheck: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            GradientIcon(symbol: "lock.shield.fill", colors: [Theme.warning, Color.orange], size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text("Grant Full Disk Access for complete results").font(.callout.weight(.semibold))
                Text("macOS protects some folders (Mail, Safari, other apps' containers). Without access, those are skipped and reported as unreadable.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Check Again", action: onRecheck).buttonStyle(SecondaryButtonStyle())
            Button("Open Settings", action: onOpenSettings).buttonStyle(PrimaryButtonStyle(colors: [Theme.warning, .orange]))
        }
        .card(padding: 14)
    }
}
