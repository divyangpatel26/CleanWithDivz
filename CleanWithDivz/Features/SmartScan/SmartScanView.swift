import SwiftUI

struct SmartScanView: View {
    let vm: SmartScanViewModel

    var body: some View {
        ZStack {
            FeatureBackground(tint: Theme.blue)
            Group {
                switch vm.phase {
                case .idle:
                    DashboardView(vm: vm)
                case .scanning(let stage):
                    SmartScanProgressView(vm: vm, stage: stage)
                case .finished:
                    SmartScanResultsView(vm: vm)
                case .failed(let message):
                    ErrorStateView(title: "Smart Scan couldn't finish", message: message, retry: vm.start)
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.98)))
        }
        .animation(.easeInOut(duration: 0.35), value: vm.phase)
    }
}

struct SmartScanProgressView: View {
    let vm: SmartScanViewModel
    let stage: SmartScanViewModel.Stage

    var body: some View {
        VStack(spacing: 26) {
            Spacer()
            ScanButton(mode: .scanning(progress: vm.progress), title: "Scanning")
            VStack(spacing: 6) {
                Text(stage.activity).font(.pageTitle)
                Text(vm.snapshot.currentPath.isEmpty ? " " : (vm.snapshot.currentPath as NSString).abbreviatingWithTildeInPath)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 560)
            }
            HStack(spacing: 12) {
                ForEach(SmartScanViewModel.Stage.allCases) { item in
                    StageChip(stage: item, state: item.rawValue < stage.rawValue ? .done : item == stage ? .active : .pending)
                }
            }
            HStack(spacing: 36) {
                counter("Files scanned", vm.snapshot.files.formattedCount)
                counter("Folders scanned", vm.snapshot.folders.formattedCount)
                counter("Data measured", vm.snapshot.bytes.formattedBytes)
            }
            Button("Stop Scan", action: vm.cancel)
                .buttonStyle(SecondaryButtonStyle())
                .keyboardShortcut(.cancelAction)
            Spacer()
        }
        .padding(Theme.pagePadding)
    }

    private func counter(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.metric).monospacedDigit().contentTransition(.numericText())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .animation(.snappy, value: value)
    }
}

private struct StageChip: View {
    enum State { case pending, active, done }
    let stage: SmartScanViewModel.Stage
    let state: State

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                switch state {
                case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success)
                case .active: ProgressView().controlSize(.small)
                case .pending: Image(systemName: stage.symbol).foregroundStyle(.secondary)
                }
            }
            .frame(width: 18)
            Text(stage.title).font(.callout.weight(state == .active ? .semibold : .regular))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Capsule().fill(state == .active ? Theme.blue.opacity(0.14) : Color.primary.opacity(0.05)))
        .opacity(state == .pending ? 0.6 : 1)
        .animation(.easeInOut, value: state == .active)
    }
}
