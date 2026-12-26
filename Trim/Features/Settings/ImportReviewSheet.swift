import SwiftUI

/// Shows a checked backup next to the current data before replacing it.
struct ImportReviewSheet: View {
    let candidate: ImportCandidate
    /// Called with an error from `commit`, after the sheet closes.
    let onError: (any Error) -> Void

    @Environment(AppState.self) private var appState
    @Environment(\.backupService) private var backup
    @Environment(\.dismiss) private var dismiss
    @State private var committed = false

    var body: some View {
        NavigationStack {
            ThemedForm {
                Section {
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                        GridRow {
                            Text("")
                            Text("Backup").bold()
                            Text("Current").bold()
                        }
                        GridRow {
                            Text("Last entry added")
                            Text(Self.dateText(candidate.backup.lastAddedAt))
                            Text(Self.dateText(candidate.current.lastAddedAt))
                        }
                        GridRow {
                            Text("Saved foods")
                            Text("\(candidate.backup.foodCount)")
                            Text("\(candidate.current.foodCount)")
                        }
                        GridRow {
                            Text("Entries")
                            Text("\(candidate.backup.entryCount)")
                            Text("\(candidate.current.entryCount)")
                        }
                    }
                    .font(.callout)
                } footer: {
                    Text("“Last entry added” is when an entry was added, not which day it was for.")
                }

                if candidate.isOlder {
                    Section {
                        Label("This backup is older than your current data.", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }

                Section {
                    Text("Replaces all your data, including your weight readings and your goal, exercise, alcohol and weight settings, with the backup's. If the backup has no weight readings, yours are removed. You can undo this once.")
                    Button("Replace data", role: .destructive, action: replace)
                }
            }
            .navigationTitle("Import backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onDisappear {
                if !committed {
                    backup.discard(candidate)
                }
            }
        }
    }

    private func replace() {
        committed = true
        do {
            try backup.commit(candidate)
            dismiss()
            appState.dataReplaced()
        } catch {
            dismiss()
            onError(error)
        }
    }

    private static func dateText(_ date: Date?) -> String {
        date?.formatted(date: .abbreviated, time: .shortened) ?? "None"
    }
}
