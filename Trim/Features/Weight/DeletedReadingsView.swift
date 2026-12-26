import GRDBQuery
import SwiftUI

/// The weigh-ins from Apple Health that were deleted in Trim. Restoring reads
/// one from Health again, because Trim doesn't keep its values.
struct DeletedReadingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.weightSync) private var weight
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @Query(DeletedReadingsRequest()) private var deleted: [DeletedWeighIn]
    @State private var alert: AlertMessage?

    var body: some View {
        ThemedList {
            ForEach(deleted) { weighIn in
                let row = AnyLayout.row(at: textSize)
                row {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Format.monthDay(weighIn.date, today: appState.today)), \(Format.time(weighIn.takenAt, utcOffset: weighIn.utcOffset))")
                        ReadingSource(name: weighIn.sourceName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Restore") { restore(weighIn) }
                        .buttonStyle(.borderless)
                }
            }
        }
        .navigationTitle("Deleted readings")
        .navigationBarTitleDisplayMode(.inline)
        // Nothing is left to restore.
        .onChange(of: deleted.isEmpty) { _, isEmpty in
            if isEmpty { dismiss() }
        }
        .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
    }

    private func restore(_ weighIn: DeletedWeighIn) {
        Task {
            do {
                try await weight.restore(weighIn)
            } catch {
                alert = AlertMessage(title: "Couldn't restore", error: error)
            }
        }
    }
}
