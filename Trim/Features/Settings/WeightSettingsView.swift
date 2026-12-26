import GRDBQuery
import SwiftUI

/// Settings → Weight: the Weight tab, body fat, and readings from Apple Health.
struct WeightSettingsView: View {
    @Environment(\.appDatabase) private var database
    @Environment(\.weightSync) private var weight
    @Query(SettingsRequest()) private var settings: AppSettings
    /// Apple Health is on, but this phone has never been asked for access to
    /// weight, which is separate from workouts.
    @State private var needsAccess = false
    @State private var alert: AlertMessage?

    var body: some View {
        ThemedForm { weightSection }
            .navigationTitle("Weight")
            .navigationBarTitleDisplayMode(.inline)
            .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.text)) }
    }

    private var weightSection: some View {
        Section {
            Toggle("Track weight", isOn: weightBinding)
            if settings.weightEnabled {
                Toggle("Show body fat", isOn: bodyFatBinding)
                if weight.isAvailable {
                    Toggle("Add weight from Apple Health", isOn: weightHealthBinding)
                }
                if settings.weightHealth, needsAccess {
                    Button("Allow access to Apple Health") {
                        askHealth { try await weight.requestAccess() }
                    }
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(
                    Self.weightFooter(settings, isAvailable: weight.isAvailable, needsAccess: needsAccess),
                    id: \.self
                ) { Text($0) }
            }
        }
        .task(id: settings.weightEnabled && settings.weightHealth) { await checkAccess() }
    }

    /// The sentences under the weight switches. Never "Connected", as for
    /// workouts.
    nonisolated static func weightFooter(_ settings: AppSettings, isAvailable: Bool, needsAccess: Bool) -> [String] {
        var parts = ["Adds a Weight tab, and uses your weight to estimate calories for runs and walks. Turning a switch off keeps the readings already added."]
        guard settings.weightEnabled, isAvailable else { return parts }
        guard settings.weightHealth else {
            let text = "Apple Health adds your past weight and body fat readings, and new ones when you open Trim."
            parts.append(settings.bodyFatEnabled ? text : "\(text) Turn on Show body fat to see body fat.")
            return parts
        }
        if needsAccess {
            parts.append("Tap Allow access to Apple Health to add readings.")
        }
        return parts
    }

    private var weightBinding: Binding<Bool> {
        Binding(
            get: { settings.weightEnabled },
            set: { on in
                perform { try database.setWeightEnabled(on) }
                // The sync was paused while Weight was off.
                if on, settings.weightHealth {
                    Task { try? await weight.sync() }
                }
            })
    }

    private var bodyFatBinding: Binding<Bool> {
        Binding(
            get: { settings.bodyFatEnabled },
            set: { on in perform { try database.setBodyFatEnabled(on) } })
    }

    private var weightHealthBinding: Binding<Bool> {
        Binding(
            get: { settings.weightHealth },
            set: { on in
                if on {
                    askHealth { try await weight.turnOn() }
                } else {
                    perform { try database.setWeightHealth(false) }
                }
            })
    }

    /// Runs a request for access, then shows its error, if any.
    private func askHealth(_ request: @escaping () async throws -> Void) {
        Task {
            do {
                try await request()
            } catch {
                alert = AlertMessage(title: "Couldn't ask for access", error: error)
            }
            await checkAccess()
        }
    }

    private func checkAccess() async {
        needsAccess = (try? await weight.needsAccess()) ?? false
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            alert = AlertMessage(error: error)
        }
    }
}
