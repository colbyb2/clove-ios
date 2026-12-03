#if DEBUG
import SwiftUI

/// Saves the whole database and settings as a named snapshot, and restores one later.
/// Snapshots use the production archive format, so restoring is the same code path as a backup.
struct DevSnapshotsView: View {
    @State private var snapshots: [DevSnapshot] = []
    @State private var showingNamePrompt = false
    @State private var draftName = ""
    @State private var pendingRestore: DevSnapshot?

    var body: some View {
        List {
            if snapshots.isEmpty {
                ContentUnavailableView {
                    Label("No snapshots", systemImage: "externaldrive.badge.plus")
                } description: {
                    Text("Save one before a risky change. Restoring it puts the data back exactly as it was.")
                }
                .listRowBackground(Color.clear)
            }
            ForEach(snapshots) { snapshot in
                SnapshotRow(snapshot: snapshot) {
                    pendingRestore = snapshot
                }
                .listRowBackground(DevStyle.cardBackground)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        delete(snapshot)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(DevStyle.screenBackground.ignoresSafeArea())
        .navigationTitle("Snapshots")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    draftName = DevSnapshotStore.defaultName()
                    showingNamePrompt = true
                } label: {
                    Label("Save snapshot", systemImage: "plus")
                }
            }
        }
        .alert("Save snapshot", isPresented: $showingNamePrompt) {
            TextField("Name", text: $draftName)
            Button("Save") { save(named: draftName) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saves all tracked data and settings to this device, separate from your backups.")
        }
        .confirmationDialog(
            pendingRestore.map { "Restore “\($0.name)”?" } ?? "",
            isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
            titleVisibility: .visible,
            presenting: pendingRestore
        ) { snapshot in
            Button("Restore", role: .destructive) { restore(snapshot) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Replaces everything currently in the app with this snapshot. A recovery checkpoint is saved first.")
        }
        .onAppear(perform: reload)
    }

    // MARK: Actions

    private func reload() {
        do {
            snapshots = try DevSnapshotStore.list(in: DevSnapshotStore.directory())
        } catch {
            snapshots = []
            DevMenu.shared.notify("Couldn't list snapshots: \(error.localizedDescription)", style: .failure)
        }
    }

    private func save(named name: String) {
        do {
            let directory = try DevSnapshotStore.directory()
            let snapshot = try DevSnapshotStore.save(named: name, in: directory)
            reload()
            DevMenu.shared.notify("Saved “\(snapshot.name)”", style: .success)
        } catch {
            DevMenu.shared.notify("Snapshot failed: \(error.localizedDescription)", style: .failure)
        }
    }

    private func restore(_ snapshot: DevSnapshot) {
        DevMenu.shared.run("Restoring…") {
            let result = try CloveArchiveManager.shared.restoreArchive(from: snapshot.url)
            return "Restored “\(snapshot.name)”: \(result.dailyLogCount) days, \(result.symptomCount) symptoms, \(result.medicationCount) medications"
        }
    }

    private func delete(_ snapshot: DevSnapshot) {
        do {
            try DevSnapshotStore.delete(snapshot)
            reload()
            DevMenu.shared.notify("Deleted “\(snapshot.name)”", style: .info)
        } catch {
            DevMenu.shared.notify("Delete failed: \(error.localizedDescription)", style: .failure)
        }
    }
}

private struct SnapshotRow: View {
    let snapshot: DevSnapshot
    let onRestore: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            DevIcon(systemName: "externaldrive.fill", tint: .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(snapshot.name)
                    .font(.body)
                    .foregroundStyle(CloveColors.primaryText)
                Text("\(snapshot.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(ByteCountFormatter.string(fromByteCount: snapshot.byteCount, countStyle: .file))")
                    .font(.caption)
                    .foregroundStyle(CloveColors.secondaryText)
            }
            Spacer(minLength: 8)
            ShareLink(item: snapshot.url) {
                Image(systemName: "square.and.arrow.up")
                    .font(.body.weight(.semibold))
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("Share \(snapshot.name)")
            Button(action: onRestore) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.body.weight(.semibold))
                    .frame(width: 36, height: 36)
            }
            .accessibilityLabel("Restore \(snapshot.name)")
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 4)
    }
}
#endif
