import SwiftUI

/// Placeholders used only when a view is shown without the app's real
/// services, as in previews.
private enum PreviewServices {
    static let database: AppDatabase = {
        do {
            return try AppDatabase.inMemory()
        } catch {
            fatalError("Couldn't create an in-memory database: \(error)")
        }
    }()

    static let backup = BackupService(
        database: database,
        snapshotURL: URL.temporaryDirectory.appending(path: "TrimPreview/pre-import.sqlite"))

    /// Previews never reach Open Food Facts.
    static let scan = ScanLookup(database: database, lookup: OfflineLookup())

    /// Previews have no Apple Health.
    static let health = HealthSync(database: database, source: NoWorkouts(), deviceID: { nil })
    static let weight = WeightSync(database: database, source: NoReadings(), deviceID: { nil })

    static let steps = StepSync(database: database, workouts: health, source: NoSteps())

    private struct NoSteps: StepSource {
        var isAvailable: Bool { false }
        func needsAccessRequest() async -> Bool { false }
        func requestAccess() async {}
        func steps(from start: Date, to end: Date, excluding excluded: [DateInterval]) async -> [LocalDate: Int] { [:] }
    }

    private struct NoWorkouts: WorkoutSource {
        var isAvailable: Bool { false }
        func needsAccessRequest() async -> Bool { false }
        func requestAccess() async {}
        func changes(since: Date, anchor: Data?) async -> WorkoutChanges {
            WorkoutChanges(added: [], deleted: [], anchor: Data())
        }
        func workouts(ids: Set<UUID>) async -> [HealthWorkout] { [] }
    }

    private struct NoReadings: WeightSource {
        var isAvailable: Bool { false }
        func needsAccessRequest() async -> Bool { false }
        func requestAccess() async {}
        func changes(of kind: WeightKind, anchor: Data?) async -> ReadingChanges {
            ReadingChanges(added: [], deleted: [], anchor: Data())
        }
        func readings(of kind: WeightKind, ids: Set<UUID>) async -> [HealthReading] { [] }
    }

    private struct OfflineLookup: OFFLookup {
        func product(code: String) async -> OFFLookupResult { .networkError }
        func search(text: String) async -> OFFSearchResult { .networkError }
    }
}

extension EnvironmentValues {
    @Entry var appDatabase: AppDatabase = PreviewServices.database
    @Entry var backupService: BackupService = PreviewServices.backup
    /// The bundled Canadian Nutrient File, or nil when it can't be opened.
    @Entry var cnfDatabase: CNFDatabase? = nil
    /// The bundled restaurant menus, or nil when they can't be opened.
    @Entry var restaurantDatabase: RestaurantDatabase? = nil
    @Entry var scanLookup: ScanLookup = PreviewServices.scan
    @Entry var healthSync: HealthSync = PreviewServices.health
    @Entry var stepSync: StepSync = PreviewServices.steps
    @Entry var weightSync: WeightSync = PreviewServices.weight
}
