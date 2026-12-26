import Foundation

/// Whether the welcome screen is waiting to be shown: from a new install or a
/// factory reset until Continue is tapped.
enum Welcome {
    /// The `UserDefaults` key. Set while the screen is waiting, not once it has
    /// been seen: people who had Trim before this screen have no value, and
    /// mustn't get it when they update.
    static let pendingKey = "welcomePending"

    /// Called before the database is opened, which creates its file. Never
    /// clears the flag, so closing the app before Continue brings the screen
    /// back.
    static func checkFirstLaunch(directory: URL = .personalDataFolder, defaults: UserDefaults = .standard) {
        let path = AppDatabase.personalFile(in: directory).path(percentEncoded: false)
        if !FileManager.default.fileExists(atPath: path) {
            defaults.set(true, forKey: pendingKey)
        }
    }

    /// Called at the end of a factory reset, once the data and the app's
    /// `UserDefaults`, this flag included, are gone.
    static func startAgain(_ database: AppDatabase, defaults: UserDefaults = .standard) throws {
        defaults.set(true, forKey: pendingKey)
        try startWithExerciseOff(database, defaults: defaults)
    }

    /// While the screen is waiting, exercise starts off like the other
    /// trackers, so that each one is chosen. Saved rather than made the
    /// default: with no saved value exercise is on, which people who had Trim
    /// before and never changed it rely on. A choice already made on the
    /// screen is kept.
    static func startWithExerciseOff(_ database: AppDatabase, defaults: UserDefaults = .standard) throws {
        guard defaults.bool(forKey: pendingKey) else { return }
        try database.setExerciseModeIfUnset(.off)
    }
}
