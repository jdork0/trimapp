import Combine
import SwiftUI

@main
struct TrimApp: App {
    @State private var launch = Launch.open()
    @State private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                switch launch {
                case .success(let services):
                    RootView()
                        .environment(\.appDatabase, services.database)
                        .environment(\.backupService, services.backup)
                        .environment(\.cnfDatabase, services.cnf)
                        .environment(\.restaurantDatabase, services.restaurants)
                        .environment(\.scanLookup, services.scan)
                        .environment(\.healthSync, services.health)
                        .environment(\.stepSync, services.steps)
                        .environment(\.weightSync, services.weight)
                case .failure(let error):
                    DatabaseErrorView(error: error)
                }
            }
            .environment(appState)
            .onOpenURL { appState.open($0) }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
                appState.refreshToday()
                addEverydayMeals()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                appState.refreshToday()
                addEverydayMeals()
                syncHealth()
            }
        }
        // After an import, an undo or a factory reset.
        .onChange(of: appState.dataGeneration) {
            addEverydayMeals()
            syncHealth()
        }
    }

    /// Adds the everyday meals to today, and to missed days where that is on.
    /// A failure adds nothing and is tried again the next time.
    private func addEverydayMeals() {
        guard case .success(let services) = launch else { return }
        try? services.database.addEverydayMeals(today: appState.today)
    }

    /// Adds new workouts, steps, weight and body fat from Apple Health, for the
    /// switches that are on. Two tasks, so that weight doesn't wait for the
    /// others or stop them. The step sync runs the workout sync first. A failed sync changes nothing and is tried again the
    /// next time.
    private func syncHealth() {
        guard case .success(let services) = launch else { return }
        Task { try? await services.steps.sync() }
        Task { try? await services.weight.sync() }
    }
}

/// The services opened at launch.
private struct Services {
    let database: AppDatabase
    let backup: BackupService
    /// Nil when the bundled `cnf.sqlite` can't be opened.
    let cnf: CNFDatabase?
    /// Nil when the bundled `restaurants.sqlite` can't be opened.
    let restaurants: RestaurantDatabase?
    let scan: ScanLookup
    let health: HealthSync
    let steps: StepSync
    let weight: WeightSync
}

private enum Launch {
    static func open() -> Result<Services, any Error> {
        // First: opening the database creates its file.
        Welcome.checkFirstLaunch()
        return Result {
            let database = try AppDatabase.openPersonal()
            // A failure leaves exercise on, which the welcome screen shows.
            try? Welcome.startWithExerciseOff(database)
            let cnf = CNFDatabase.openBundled()
            let off = OFFDatabase.openBundled()
            // Past CNF and Open Food Facts rows get the nutrients Trim didn't
            // store before v8. A failure leaves them unknown and doesn't stop
            // the app; the next launch tries again.
            let fillNutrients: @Sendable () -> Void = { _ = try? database.fillNutrients(cnf: cnf, off: off) }
            fillNutrients()
            let deviceID: @Sendable () async -> String? = {
                await MainActor.run { UIDevice.current.identifierForVendor?.uuidString }
            }
            let health = HealthSync(database: database, source: HealthKitWorkoutSource(), deviceID: deviceID)
            return Services(
                database: database, backup: .live(database: database, afterImport: fillNutrients), cnf: cnf,
                restaurants: RestaurantDatabase.openBundled(),
                scan: ScanLookup(database: database, lookup: OFFClient.live, offline: off),
                health: health,
                steps: StepSync(database: database, workouts: health, source: HealthKitStepSource()),
                weight: WeightSync(database: database, source: HealthKitWeightSource(), deviceID: deviceID))
        }
    }
}

/// Shown when the personal database can't be opened. The file is never
/// deleted or recreated.
private struct DatabaseErrorView: View {
    let error: any Error

    var body: some View {
        ContentUnavailableView {
            Label("Your data couldn't be opened", systemImage: "exclamationmark.triangle")
        } description: {
            Text(error.localizedDescription)
            Text("Nothing was changed or deleted. Install a newer build of Trim when there is one.")
        }
    }
}
