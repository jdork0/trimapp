import Foundation
import GRDB

/// Why a picked file can't be imported. Each case has its own message.
enum ImportError: Error, LocalizedError {
    case notADatabase
    case notThisApp
    case damaged
    case newerVersion
    case unexpectedSchema
    case couldNotRead(underlying: any Error)

    var errorDescription: String? {
        switch self {
        case .notADatabase:
            "This file isn't a Trim backup. It isn't a database file."
        case .notThisApp:
            "This database wasn't made by Trim."
        case .damaged:
            "This backup is damaged and can't be imported."
        case .newerVersion:
            "This backup was made by a newer version of Trim. Install the newer build, then import it."
        case .unexpectedSchema:
            "This backup's tables don't match what Trim expects, so it wasn't imported."
        case .couldNotRead(let underlying):
            "The file couldn't be read: \(underlying.localizedDescription)"
        }
    }
}

/// When the newest entry was added, and how much data there is.
struct DataSummary: Hashable, Sendable {
    /// The newest `created_at` over food, exercise and drink entries and
    /// typed weigh-ins. Workouts and readings synced from Apple Health don't
    /// count: on a new phone one would make a good backup look older.
    var lastAddedAt: Date?
    /// Saved foods, without the foods that stand for recipes.
    var foodCount: Int
    /// Food, exercise and drink entries, and typed weigh-ins, one each with or
    /// without body fat. Readings from Apple Health don't count, because Trim
    /// can read them again.
    var entryCount: Int
}

/// A checked, migrated copy of a picked backup, waiting for the user to
/// confirm or cancel.
struct ImportCandidate: Hashable, Identifiable, Sendable {
    var tempURL: URL
    var backup: DataSummary
    var current: DataSummary
    var isOlder: Bool

    var id: URL { tempURL }
}

/// Export, import, undo and factory reset of the personal database.
final class BackupService: Sendable {
    let database: AppDatabase
    /// `pre-import.sqlite`: the live data as it was before the last import.
    let snapshotURL: URL
    /// Runs after an import or an undo has replaced the live data: the app
    /// fills in nutrients the backup didn't have (`AppDatabase.fillNutrients`).
    let afterImport: @Sendable () -> Void

    init(database: AppDatabase, snapshotURL: URL, afterImport: @escaping @Sendable () -> Void = {}) {
        self.database = database
        self.snapshotURL = snapshotURL
        self.afterImport = afterImport
    }

    /// The service for the app's own data folder.
    static func live(database: AppDatabase, afterImport: @escaping @Sendable () -> Void) -> BackupService {
        BackupService(
            database: database, snapshotURL: URL.personalDataFolder.appending(path: "pre-import.sqlite"),
            afterImport: afterImport)
    }

    /// True while an undo snapshot exists. Checked on every read; nothing
    /// else keeps this state.
    var hasUndoSnapshot: Bool {
        FileManager.default.fileExists(atPath: snapshotURL.path(percentEncoded: false))
    }

    // MARK: Export

    /// Writes a self-contained copy of the live database to a new temporary
    /// folder and returns its URL. The caller removes the folder when the
    /// file exporter finishes or is cancelled.
    func export(now: Date = .now) throws -> URL {
        let folder = try makeTemporaryFolder()
        let url = folder.appending(path: "Trim-\(Self.fileStamp(now)).sqlite")
        do {
            try vacuum(into: url)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        return url
    }

    // MARK: Import

    /// Copies the picked file, checks and migrates the copy, and summarizes
    /// it next to the live data. Nothing live changes.
    func inspect(pickedURL: URL) async throws -> ImportCandidate {
        try inspectNow(pickedURL: pickedURL)
    }

    /// The synchronous body of `inspect`, so GRDB's blocking `read` is used.
    private func inspectNow(pickedURL: URL) throws -> ImportCandidate {
        let folder = try makeTemporaryFolder()
        var keepFolder = false
        defer {
            if !keepFolder {
                try? FileManager.default.removeItem(at: folder)
            }
        }

        let copyURL = folder.appending(path: "import.sqlite")
        try Self.coordinatedCopy(from: pickedURL, to: copyURL)

        let backupSummary: DataSummary
        do {
            let queue = try Self.openChecked(copyURL)
            backupSummary = try queue.read(Self.summary)
            try queue.close()
        }
        let currentSummary = try database.reader.read(Self.summary)

        keepFolder = true
        return ImportCandidate(
            tempURL: copyURL,
            backup: backupSummary,
            current: currentSummary,
            isOlder: Self.isOlder(backup: backupSummary, current: currentSummary))
    }

    /// Saves the undo snapshot, then replaces the whole live database with
    /// the candidate, settings included. The caller then increases
    /// `AppState.dataGeneration`.
    func commit(_ candidate: ImportCandidate) throws {
        defer { discard(candidate) }
        try saveSnapshot()
        try replaceLiveData(with: candidate.tempURL)
        afterImport()
    }

    /// Removes the candidate's temporary folder without importing.
    func discard(_ candidate: ImportCandidate) {
        try? FileManager.default.removeItem(at: candidate.tempURL.deletingLastPathComponent())
    }

    /// Checks and migrates the snapshot, puts it back as the live data, then
    /// deletes it, so undo works only once.
    func undoLastImport() throws {
        guard hasUndoSnapshot else { throw AppDatabaseError.notFound }
        try replaceLiveData(with: snapshotURL)
        try FileManager.default.removeItem(at: snapshotURL)
        afterImport()
    }

    // MARK: Factory reset

    /// Deletes the undo snapshot and everything in the live database, which
    /// is left as a first launch creates it. It can't be undone. When it
    /// throws, the live data is unchanged. The caller then resets what is
    /// kept outside the database (`SettingsView`).
    func factoryReset() throws {
        // First, so that an error never comes after the live data is gone.
        if hasUndoSnapshot {
            try FileManager.default.removeItem(at: snapshotURL)
        }
        try AppDatabase.inMemory().reader.backup(to: database.writer)
        // The copy is written to the WAL file, and the old rows stay in
        // `personal.sqlite` until a checkpoint. A failure isn't thrown: the
        // reset is done, and a later checkpoint overwrites them.
        try? database.writer.barrierWriteWithoutTransaction { db in
            _ = try db.checkpoint(.truncate)
        }
    }

    /// Removes everything in `folder`, for a factory reset: an export or
    /// import cut short when the app was closed leaves a full copy of the
    /// data in the app's temporary folder. Files that can't be removed are
    /// left for iOS to clear.
    static func removeTemporaryFiles(in folder: URL) {
        let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        for file in files ?? [] {
            try? FileManager.default.removeItem(at: file)
        }
    }

    // MARK: Steps

    private func saveSnapshot() throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: snapshotURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if hasUndoSnapshot {
            try fileManager.removeItem(at: snapshotURL)
        }
        try vacuum(into: snapshotURL)
    }

    /// Checks and migrates the file at `url`, then copies it over the live
    /// database with SQLite's backup API.
    private func replaceLiveData(with url: URL) throws {
        let source = try Self.openChecked(url)
        defer { try? source.close() }
        try source.backup(to: database.writer)
    }

    private func vacuum(into url: URL) throws {
        try database.writer.writeWithoutTransaction { db in
            try db.execute(sql: "VACUUM INTO ?", arguments: [url.path(percentEncoded: false)])
        }
    }

    private func makeTemporaryFolder() throws -> URL {
        let near = snapshotURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: near, withIntermediateDirectories: true)
        return try FileManager.default.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: near, create: true)
    }

    /// Reads the picked file through `NSFileCoordinator`, which makes iCloud
    /// download it first, and copies it to `destination`.
    private static func coordinatedCopy(from source: URL, to destination: URL) throws {
        let scoped = source.startAccessingSecurityScopedResource()
        defer {
            if scoped {
                source.stopAccessingSecurityScopedResource()
            }
        }
        var coordinationError: NSError?
        var copyError: (any Error)?
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { url in
            do {
                try FileManager.default.copyItem(at: url, to: destination)
            } catch {
                copyError = error
            }
        }
        if let error = coordinationError ?? copyError {
            throw ImportError.couldNotRead(underlying: error)
        }
    }

    /// Opens a file, rejects it if it isn't a usable Trim database,
    /// migrates it, and checks its schema against a fresh database.
    static func openChecked(_ url: URL) throws -> DatabaseQueue {
        let queue: DatabaseQueue
        do {
            queue = try DatabaseQueue(path: url.path(percentEncoded: false))
            try queue.read { db in
                let applicationID = try Int32.fetchOne(db, sql: "PRAGMA application_id") ?? 0
                guard applicationID == Migrations.applicationID else { throw ImportError.notThisApp }
                let check = try String.fetchAll(db, sql: "PRAGMA quick_check")
                guard check == ["ok"] else { throw ImportError.damaged }
                guard try !Migrations.migrator.hasBeenSuperseded(db) else { throw ImportError.newerVersion }
            }
            try Migrations.migrator.migrate(queue)
            // GRDB checks foreign keys only while a migration runs, so a
            // file already at the current version, such as an entry whose
            // slot isn't in `meal_slot`, is checked here.
            let violations = try queue.read { db in try Row.fetchAll(db, sql: "PRAGMA foreign_key_check") }
            guard violations.isEmpty else { throw ImportError.damaged }
        } catch let error as ImportError {
            throw error
        } catch let error as DatabaseError {
            throw importError(for: error)
        } catch {
            throw ImportError.couldNotRead(underlying: error)
        }

        let expected = try AppDatabase.inMemory().reader.read(SchemaSignature.init)
        let actual = try queue.read(SchemaSignature.init)
        guard actual == expected else {
            try? queue.close()
            throw ImportError.unexpectedSchema
        }
        return queue
    }

    private static func importError(for error: DatabaseError) -> ImportError {
        switch error.resultCode {
        case .SQLITE_NOTADB: .notADatabase
        case .SQLITE_CORRUPT: .damaged
        default: .couldNotRead(underlying: error)
        }
    }

    static func summary(_ db: Database) throws -> DataSummary {
        let last = try Double.fetchOne(db, sql: """
            SELECT max(created_at) FROM (
                SELECT max(created_at) AS created_at FROM log_entry
                UNION ALL
                SELECT max(created_at) FROM exercise_entry WHERE health_uuid IS NULL
                UNION ALL
                SELECT max(created_at) FROM drink_entry
                UNION ALL
                SELECT max(created_at) FROM weight_reading WHERE health_uuid IS NULL)
            """)
        let foods = try Int.fetchOne(db, sql: """
            SELECT count(*) FROM food
            WHERE id NOT IN (SELECT recipe_food_id FROM meal WHERE recipe_food_id IS NOT NULL)
            """) ?? 0
        let entries = try Int.fetchOne(db, sql: """
            SELECT (SELECT count(*) FROM log_entry) + (SELECT count(*) FROM exercise_entry)
                + (SELECT count(*) FROM drink_entry)
                + (SELECT count(*) FROM weight_reading WHERE health_uuid IS NULL AND kind = 'weight')
            """) ?? 0
        return DataSummary(
            lastAddedAt: last.map(Date.init(timeIntervalSince1970:)), foodCount: foods, entryCount: entries)
    }

    /// The backup is older when its newest entry was added before the current
    /// data's newest entry, or when it has no entries and the current data has.
    static func isOlder(backup: DataSummary, current: DataSummary) -> Bool {
        switch (backup.lastAddedAt, current.lastAddedAt) {
        case let (backupDate?, currentDate?): backupDate < currentDate
        case (nil, _?): true
        default: false
        }
    }

    private static func fileStamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        return formatter.string(from: date)
    }
}

/// The parts of a schema the import compares: every `(type, name)` in
/// `sqlite_master`, and each table's columns. CHECK constraints, defaults
/// and trigger bodies aren't compared.
struct SchemaSignature: Equatable {
    struct Column: Equatable {
        var name: String
        var type: String
        var notNull: Bool
        var primaryKey: Int
    }

    var objects: Set<String>
    var columns: [String: [Column]]

    init(_ db: Database) throws {
        let rows = try Row.fetchAll(db, sql: """
            SELECT type, name FROM sqlite_master WHERE name NOT LIKE 'sqlite\\_%' ESCAPE '\\'
            """)
        objects = Set(rows.map { "\($0["type"] as String):\($0["name"] as String)" })
        var columns: [String: [Column]] = [:]
        for row in rows where (row["type"] as String) == "table" {
            let table: String = row["name"]
            columns[table] = try Row.fetchAll(db, sql: "SELECT * FROM pragma_table_info(?)", arguments: [table]).map {
                Column(name: $0["name"], type: $0["type"], notNull: $0["notnull"], primaryKey: $0["pk"])
            }
        }
        self.columns = columns
    }
}
