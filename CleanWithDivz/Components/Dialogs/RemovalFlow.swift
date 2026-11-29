import Observation
import SwiftUI

/// State machine for review → confirm → progress → report, shared by every destructive action.
@MainActor
@Observable
final class RemovalFlowModel: Identifiable {
    struct Item: Identifiable, Hashable {
        let id: URL
        let name: String
        let detail: String
        let size: Int64
        var badge: String?
    }

    enum Phase: Equatable {
        case review
        case running(completed: Int, total: Int)
        case finished(RemovalOutcome)
    }

    let id = UUID()
    let title: String
    let message: String
    let confirmTitle: String
    let mode: RemovalMode
    let requiresFinalConfirmation: Bool
    let items: [Item]
    var phase: Phase = .review
    var showFinalConfirmation = false
    var acknowledgedPermanent = false

    @ObservationIgnored private let action: @MainActor (RemovalFlowModel) async -> RemovalOutcome

    init(title: String, message: String, confirmTitle: String, mode: RemovalMode, requiresFinalConfirmation: Bool,
         items: [Item], action: @escaping @MainActor (RemovalFlowModel) async -> RemovalOutcome) {
        self.title = title
        self.message = message
        self.confirmTitle = confirmTitle
        self.mode = mode
        self.requiresFinalConfirmation = requiresFinalConfirmation || mode == .permanent
        self.items = items
        self.action = action
    }

    var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }
    var isRunning: Bool { if case .running = phase { true } else { false } }

    /// Called by the primary button; shows the final confirmation dialog when required.
    func requestConfirm() {
        if requiresFinalConfirmation { showFinalConfirmation = true } else { execute() }
    }

    func execute() {
        guard phase == .review else { return }
        phase = .running(completed: 0, total: items.count)
        Task {
            let outcome = await action(self)
            phase = .finished(outcome)
        }
    }

    func updateProgress(_ completed: Int) {
        if case .running = phase { phase = .running(completed: completed, total: items.count) }
    }
}

/// Presents the active removal flow from anywhere in the app.
@MainActor
@Observable
final class RemovalCoordinator {
    var active: RemovalFlowModel?

    func present(_ flow: RemovalFlowModel) { active = flow }
}

struct RemovalSheet: View {
    @Bindable var flow: RemovalFlowModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            switch flow.phase {
            case .review: review
            case .running(let completed, let total): running(completed, total)
            case .finished(let outcome): report(outcome)
            }
        }
        .frame(width: 600, height: 540)
        .interactiveDismissDisabled(flow.isRunning)
        .confirmationDialog(confirmationTitle, isPresented: $flow.showFinalConfirmation, titleVisibility: .visible) {
            Button(flow.confirmTitle, role: .destructive) { flow.execute() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(flow.mode == .trash
                 ? "You can restore items from the Trash until it's emptied."
                 : "Permanently deleted items can't be recovered.")
        }
    }

    private var confirmationTitle: String {
        let verb = flow.mode == .trash ? "Move" : "Permanently delete"
        let suffix = flow.mode == .trash ? " to the Trash" : ""
        return "\(verb) \(flow.items.count.formattedCount) item\(flow.items.count == 1 ? "" : "s") (\(flow.totalSize.formattedBytes))\(suffix)?"
    }

    // MARK: Review

    private var review: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                GradientIcon(symbol: flow.mode == .trash ? "trash.fill" : "exclamationmark.triangle.fill",
                             colors: flow.mode == .trash ? [Theme.blue, Theme.purple] : Theme.dangerColors, size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(flow.title).font(.pageTitle)
                    Text(flow.message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            .padding(22)

            List(flow.items) { item in
                HStack(spacing: 10) {
                    FileIconView(url: item.id, size: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(item.name).lineLimit(1)
                            if let badge = item.badge {
                                Text(badge).font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6).padding(.vertical, 1)
                                    .background(Capsule().fill(Theme.warning.opacity(0.18)))
                            }
                        }
                        Text(item.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Text(item.size.formattedBytes).monospacedDigit().foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))

            VStack(spacing: 12) {
                HStack {
                    Text("\(flow.items.count.formattedCount) items").foregroundStyle(.secondary)
                    Spacer()
                    Text("Total: ").foregroundStyle(.secondary)
                    Text(flow.totalSize.formattedBytes).font(.metricSmall).monospacedDigit()
                }
                if flow.mode == .permanent {
                    Toggle("I understand these items will be permanently deleted and can't be restored.",
                           isOn: $flow.acknowledgedPermanent)
                        .toggleStyle(.checkbox)
                        .font(.callout)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Label("Items are moved to the Trash, so you can restore them.", systemImage: "arrow.uturn.backward.circle")
                        .font(.callout).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Spacer()
                    // Cancel is the keyboard default; destructive confirmation always needs an explicit click.
                    Button("Cancel") { dismiss() }.keyboardShortcut(.defaultAction)
                    Button(flow.confirmTitle) { flow.requestConfirm() }
                        .buttonStyle(PrimaryButtonStyle(colors: flow.mode == .trash ? [Theme.blue, Theme.purple] : Theme.dangerColors))
                        .disabled(flow.items.isEmpty || (flow.mode == .permanent && !flow.acknowledgedPermanent))
                }
            }
            .padding(20)
        }
    }

    // MARK: Running

    private func running(_ completed: Int, _ total: Int) -> some View {
        VStack(spacing: 20) {
            ProgressRing(progress: total > 0 ? Double(completed) / Double(total) : 0, lineWidth: 10)
                .frame(width: 110, height: 110)
                .overlay(Text("\(completed)/\(total)").font(.metricSmall).monospacedDigit())
            Text(flow.mode == .trash ? "Moving items to the Trash…" : "Deleting items…").font(.pageTitle)
            Text("Please keep CleanWithDivz open until this finishes.").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Report

    private func report(_ outcome: RemovalOutcome) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                GradientIcon(symbol: outcome.failed.isEmpty ? "checkmark" : "exclamationmark",
                             colors: outcome.failed.isEmpty ? [Theme.teal, Theme.success] : [Theme.warning, .orange], size: 64)
                Text(outcome.bytesRecovered.formattedBytes).font(.heroTitle).monospacedDigit()
                Text(outcome.mode == .trash ? "moved to the Trash" : "permanently removed").foregroundStyle(.secondary)
                Text("\(outcome.removed.count.formattedCount) succeeded · \(outcome.failed.count.formattedCount) failed")
                    .font(.callout)
            }
            .padding(.vertical, 24)

            if !outcome.failed.isEmpty {
                List(outcome.failed) { failure in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(failure.url.lastPathComponent).lineLimit(1)
                        Text(failure.reason).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .listStyle(.inset)
            } else {
                Spacer()
            }

            HStack {
                if outcome.mode == .trash, !outcome.removed.isEmpty {
                    Button("Open Trash") { FinderActions.openTrash() }.buttonStyle(SecondaryButtonStyle())
                }
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
            }
            .padding(20)
        }
    }
}

struct ToastOverlay: View {
    let toasts: ToastCenter

    var body: some View {
        ZStack {
            if let toast = toasts.current {
                HStack(spacing: 10) {
                    Image(systemName: toast.style.symbol).foregroundStyle(toast.style.color)
                    Text(toast.message).lineLimit(2)
                    Button { toasts.dismiss() } label: { Image(systemName: "xmark").font(.caption.weight(.bold)) }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
                .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .id(toast.id)
            }
        }
        .padding(.bottom, 78)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: toasts.current)
    }
}
