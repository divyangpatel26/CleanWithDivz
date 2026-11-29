import SwiftUI

struct AppDetailView: View {
    @Bindable var vm: UninstallerViewModel
    let app: InstalledApp

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    facts
                    associatedSection
                }
                .padding(20)
            }
            footer
        }
        .background(.background.opacity(0.4))
    }

    private var header: some View {
        HStack(spacing: 14) {
            FileIconView(url: app.url, size: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.pageTitle).lineLimit(2)
                Text([app.version.map { "Version \($0)" }, app.developer].compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(.secondary).lineLimit(2)
                HStack(spacing: 6) {
                    if app.isAppStore { tag("App Store", Theme.blue) }
                    if vm.isRunning(app) { tag("Running", Theme.success) }
                    if app.requiresAdmin { tag("Admin", Theme.warning) }
                    if app.isSystemProtected { tag("System", Theme.neutral) }
                }
            }
        }
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text).font(.caption2.weight(.semibold))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.16)))
            .foregroundStyle(color)
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: 8) {
            DetailRow(label: "App size", value: app.size.formattedBytes)
            DetailRow(label: "Installed", value: app.installDate?.shortDisplay ?? "Unknown")
            DetailRow(label: "Last opened", value: app.lastOpened?.relativeDisplay ?? "Unknown")
            DetailRow(label: "Bundle ID", value: app.bundleID ?? "—", selectable: true)
            if let team = app.teamID { DetailRow(label: "Team ID", value: team, selectable: true) }
            HStack {
                DetailRow(label: "Location", value: app.url.parentDisplayPath)
                Button("Reveal") { vm.reveal(app) }.buttonStyle(.link)
            }
        }
        .card(padding: 14)
    }

    @ViewBuilder
    private var associatedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Related Files").font(.sectionTitle)
                Spacer()
                if !vm.associated.isEmpty {
                    Text(vm.associated.reduce(Int64(0)) { $0 + $1.size }.formattedBytes)
                        .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            if vm.isLoadingAssociated {
                HStack { ProgressView().controlSize(.small); Text("Looking in ~/Library…").foregroundStyle(.secondary) }
            } else if vm.associated.isEmpty {
                Text("No related files were found in your Library folder.").font(.callout).foregroundStyle(.secondary)
            } else {
                ForEach(AssociatedFileKind.allCases) { kind in
                    let files = vm.associated.filter { $0.kind == kind }
                    if !files.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(kind.title, systemImage: kind.symbol).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            ForEach(files) { file in fileRow(file) }
                        }
                    }
                }
                Text("Only files that can be reliably matched to this app are listed. Items marked “Shared” are also used by another installed app and aren't selected.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .card(padding: 14)
    }

    private func fileRow(_ file: AssociatedFile) -> some View {
        HStack(spacing: 8) {
            SelectionCheckbox(isOn: vm.selectedAssociated.contains(file.url)) { vm.setAssociated(file, selected: $0) }
                .disabled(app.isSystemProtected)
            FileIconView(url: file.url, size: 18)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Text(file.url.lastPathComponent).font(.callout).lineLimit(1).truncationMode(.middle)
                    if file.isShared {
                        Text("Shared").font(.caption2.weight(.semibold)).foregroundStyle(Theme.warning)
                    }
                }
                Text(file.reason).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Text(file.size.formattedBytes).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            Button { FinderActions.reveal([file.url]) } label: { Image(systemName: "magnifyingglass") }
                .buttonStyle(.plain).foregroundStyle(.secondary).help("Reveal in Finder")
        }
    }

    private var footer: some View {
        VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Recoverable").font(.caption).foregroundStyle(.secondary)
                    Text((app.size + vm.selectedAssociatedSize).formattedBytes).font(.metricSmall).monospacedDigit()
                }
                Spacer()
                Button("Uninstall", systemImage: "trash") { vm.requestUninstall(app) }
                    .buttonStyle(PrimaryButtonStyle(colors: Theme.dangerColors, large: true))
                    .disabled(app.isSystemProtected || vm.isLoadingAssociated)
            }
            if app.isSystemProtected {
                Text("This app is part of macOS and can't be removed.").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}
