import Foundation
import GRDB

/// What a sync of one kind of reading starts from, read from the settings.
struct WeightSyncState: Hashable, Sendable {
    var kind: WeightKind
    /// The stored bookmark: the phone's ID, a colon and Health's anchor.
    var anchor: String?

    /// Nil unless Weight and its Apple Health switch are both on.
    static func fetch(_ db: Database, kind: WeightKind) throws -> WeightSyncState? {
        let settings = try AppSettings.fetch(db)
        guard settings.weightEnabled, settings.weightHealth else { return nil }
        let anchor = try String.fetchOne(
            db, sql: "SELECT value FROM setting WHERE key = ?", arguments: [kind.anchorKey.rawValue])
        return WeightSyncState(kind: kind, anchor: anchor)
    }
}

// Weight and body fat. Every write is one transaction.
extension AppDatabase {
    // MARK: Typed weigh-ins

    /// What an edit does to a weigh-in's body fat.
    enum BodyFatEdit: Hashable, Sendable {
        /// Leaves its value alone, as while body fat is hidden.
        case keep
        case set(Double)
        case remove
    }

    /// Adds a typed weigh-in, with its time cut to the whole minute. Its day is
    /// the one in `timeZone`, whose UTC offset is stored with it.
    @discardableResult
    func addWeighIn(
        weight: Double, bodyFat: Double?, takenAt: Date, now: Date = .now, timeZone: TimeZone = .current
    ) throws -> WeighIn {
        let minute = try Self.checkedMinute(weight: weight, bodyFat: bodyFat, takenAt: takenAt, now: now)
        return try writer.write { db in
            guard try Self.typedReadingIDs(at: minute, db).isEmpty else { throw AppDatabaseError.readingTimeTaken }
            func insert(_ kind: WeightKind, _ value: Double) throws -> WeightReading {
                var reading = WeightReading(
                    kind: kind, value: value, date: Self.day(of: minute, in: timeZone), takenAt: minute,
                    utcOffset: timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: minute)),
                    createdAt: now.timeIntervalSince1970)
                try reading.insert(db)
                return reading
            }
            return WeighIn(weight: try insert(.weight, weight), bodyFat: try bodyFat.map { try insert(.bodyFat, $0) })
        }
    }

    /// Saves an edit of `opened`, a typed weigh-in as it was read. When the
    /// minute changes, the day is worked out again in the stored UTC offset,
    /// which never changes, so an edit made while travelling doesn't move it.
    func updateWeighIn(
        _ opened: WeighIn, weight: Double, bodyFat: BodyFatEdit, takenAt: Date, now: Date = .now
    ) throws {
        guard opened.sourceId == nil else { throw AppDatabaseError.readingFromHealth }
        var newBodyFat: Double?
        if case .set(let value) = bodyFat { newBodyFat = value }
        let minute = try Self.checkedMinute(weight: weight, bodyFat: newBodyFat, takenAt: takenAt, now: now)
        try writer.write { db in
            guard let id = opened.weight?.id, let stored = try Self.weighIn(containing: id, db), var row = stored.weight
            else { throw AppDatabaseError.notFound }
            let own = [stored.id.weight, stored.id.bodyFat]
            guard try Self.typedReadingIDs(at: minute, db).allSatisfy(own.contains) else {
                throw AppDatabaseError.readingTimeTaken
            }
            row.value = weight
            if minute != Self.minute(of: row.takenAt) {
                row.takenAt = minute
                row.date = Self.day(of: minute, in: TimeZone(secondsFromGMT: row.utcOffset) ?? .gmt)
            }
            try row.update(db)

            if bodyFat == .remove {
                _ = try stored.bodyFat?.delete(db)
            } else if var other = stored.bodyFat {
                other.value = newBodyFat ?? other.value
                other.takenAt = row.takenAt
                other.date = row.date
                try other.update(db)
            } else if let newBodyFat {
                var other = WeightReading(
                    kind: .bodyFat, value: newBodyFat, date: row.date, takenAt: row.takenAt,
                    utcOffset: row.utcOffset, createdAt: now.timeIntervalSince1970)
                try other.insert(db)
            }
        }
    }

    /// Checks a typed weigh-in's values and gives its time, cut to the minute.
    private static func checkedMinute(weight: Double, bodyFat: Double?, takenAt: Date, now: Date) throws -> Double {
        guard WeightKind.weight.isValid(weight) else { throw AppDatabaseError.weightOutOfRange }
        if let bodyFat, !WeightKind.bodyFat.isValid(bodyFat) { throw AppDatabaseError.bodyFatOutOfRange }
        guard takenAt <= now else { throw AppDatabaseError.readingInFuture }
        return minute(of: takenAt.timeIntervalSince1970)
    }

    private static func minute(of seconds: Double) -> Double {
        (seconds / 60).rounded(.down) * 60
    }

    private static func day(of seconds: Double, in timeZone: TimeZone) -> LocalDate {
        .today(calendar: .gregorian(timeZone: timeZone), now: Date(timeIntervalSince1970: seconds))
    }

    /// The typed readings at this minute. There is one weigh-in at most: two
    /// would join into one line.
    private static func typedReadingIDs(at minute: Double, _ db: Database) throws -> [Int64] {
        try Int64.fetchAll(
            db, sql: "SELECT id FROM weight_reading WHERE health_uuid IS NULL AND taken_at = ?", arguments: [minute])
    }

    // MARK: Deleting and restoring

    /// Deletes a weigh-in's readings. Those from Apple Health are remembered,
    /// without their values, so that a later sync doesn't add them back and the
    /// user can restore them.
    func deleteWeighIn(_ opened: WeighIn) throws {
        try writer.write { db in
            var ids = [opened.weight?.id, opened.bodyFat?.id].compactMap { $0 }
            // The other reading may have arrived since the list was read.
            if ids.count == 1, let current = try Self.weighIn(containing: ids[0], db) {
                ids = [current.weight?.id, current.bodyFat?.id].compactMap { $0 }
            }
            for id in ids {
                try db.execute(
                    sql: """
                        INSERT OR REPLACE INTO weight_deleted
                            (health_uuid, kind, date, source_id, source_name, taken_at, utc_offset)
                        SELECT health_uuid, kind, date, source_id, source_name, taken_at, utc_offset
                        FROM weight_reading WHERE id = ? AND health_uuid IS NOT NULL
                        """,
                    arguments: [id])
                try WeightReading.deleteOne(db, key: id)
            }
        }
    }

    /// Puts back readings deleted in Trim, as Health has them now. They return
    /// to the day and UTC offset they had. Skips one that is no longer deleted.
    func restoreReadings(_ readings: [HealthReading], now: Date = .now) throws {
        try writer.write { db in
            for reading in readings {
                guard let deleted = try DeletedReading.fetchOne(db, key: reading.id.uuidString) else { continue }
                try deleted.delete(db)
                var row = Self.row(for: reading, now: now)
                row.date = deleted.date
                row.utcOffset = deleted.utcOffset
                try row.insert(db)
            }
        }
    }

    /// The weigh-in that a stored reading belongs to now, nil when it is gone.
    private static func weighIn(containing id: Int64, _ db: Database) throws -> WeighIn? {
        guard let reading = try WeightReading.fetchOne(db, key: id) else { return nil }
        // Twice as far as readings join, so that one which joins a third
        // reading instead isn't taken for this one's.
        let reach = 2 * WeighIn.sameTime
        let near = try WeightReading.fetchAll(
            db, sql: "SELECT * FROM weight_reading WHERE source_id IS ? AND taken_at BETWEEN ? AND ?",
            arguments: [reading.sourceId, reading.takenAt - reach, reading.takenAt + reach])
        return WeighIn.group(near).first { $0.id.weight == id || $0.id.bodyFat == id }
    }

    // MARK: Apple Health

    /// What the next sync of `kind` starts from, or nil when there is nothing
    /// to sync: Weight or its Apple Health switch is off.
    func weightSyncState(for kind: WeightKind) throws -> WeightSyncState? {
        try reader.read { try WeightSyncState.fetch($0, kind: kind) }
    }

    /// Saves one sync's result for one kind. `readings` are all of that kind
    /// and within its limits. `expected` is the state the query used; when the
    /// stored one differs, nothing is written and the result is false. That
    /// covers two syncs at once, and a sync that finishes after an import, a
    /// factory reset or turning a switch off. A nil `newAnchor` keeps the
    /// stored one.
    ///
    /// Additions come first, so a reading its app replaces in one batch keeps
    /// its row and takes the new ID, instead of being deleted and added again.
    @discardableResult
    func applyWeightChanges(
        _ readings: [HealthReading], kind: WeightKind, deleted: [UUID], newAnchor: String?,
        expected: WeightSyncState, now: Date = .now
    ) throws -> Bool {
        try writer.write { db in
            guard try WeightSyncState.fetch(db, kind: kind) == expected else { return false }
            for reading in readings {
                try Self.apply(reading, now: now, db)
            }
            for uuid in deleted {
                try db.cachedStatement(sql: "DELETE FROM weight_reading WHERE health_uuid = ?")
                    .execute(arguments: [uuid.uuidString])
                // Kept, to keep out a copy that its app saves again.
                try db.cachedStatement(sql: "UPDATE weight_deleted SET gone_from_health = 1 WHERE health_uuid = ?")
                    .execute(arguments: [uuid.uuidString])
            }
            if let newAnchor {
                try AppSettings.write(db, key: kind.anchorKey, value: newAnchor)
            }
            return true
        }
    }

    /// Adds a reading from Health, unless Trim already has it or it was
    /// deleted.
    private static func apply(_ reading: HealthReading, now: Date, _ db: Database) throws {
        var row = row(for: reading, now: now)
        if let known: DeletedReading = try match(row, db) {
            // Health has it, so it can be restored again.
            try db.cachedStatement(sql: """
                UPDATE weight_deleted SET health_uuid = ?, source_id = ?, source_name = ?, gone_from_health = 0
                WHERE health_uuid = ?
                """).execute(arguments: [row.healthUuid, row.sourceId, row.sourceName, known.healthUuid])
        } else if let known: WeightReading = try match(row, db) {
            // Its day, UTC offset and `created_at` stay.
            var updated = known
            updated.healthUuid = row.healthUuid
            updated.value = row.value
            updated.takenAt = row.takenAt
            updated.sourceId = row.sourceId
            updated.sourceName = row.sourceName
            try updated.updateChanges(db, from: known)
        } else if try isOfDeletedWeighIn(row, db) {
            try DeletedReading(
                healthUuid: reading.id.uuidString, kind: row.kind, date: row.date, sourceId: reading.sourceID,
                sourceName: reading.sourceName, takenAt: row.takenAt, utcOffset: row.utcOffset
            ).insert(db)
        } else {
            try row.insert(db)
        }
    }

    /// The live or deleted reading that is the same one as `row`: the one with
    /// its ID, or else of its kind, at the same time and with the same source
    /// ID or name. IDs may change on a new phone, and an app can be renamed.
    /// The nearest in time wins, then the lowest ID.
    private static func match<Record: FetchableRecord & TableRecord>(
        _ row: WeightReading, _ db: Database
    ) throws -> Record? {
        let table = Record.databaseTableName
        let byID = try db.cachedStatement(sql: "SELECT * FROM \(table) WHERE health_uuid = ?")
        if let known = try Record.fetchOne(byID, arguments: [row.healthUuid]) { return known }
        // BETWEEN lets the index on live readings narrow the search.
        let byTime = try db.cachedStatement(sql: """
            SELECT * FROM \(table)
            WHERE kind = :kind AND taken_at BETWEEN :time - :window AND :time + :window
                AND abs(taken_at - :time) < :window AND (source_id = :sourceID OR source_name = :sourceName)
            ORDER BY abs(taken_at - :time), \(table == WeightReading.databaseTableName ? "id" : "health_uuid")
            LIMIT 1
            """)
        return try Record.fetchOne(byTime, arguments: [
            "kind": row.kind.rawValue, "time": row.takenAt, "window": WeighIn.sameTime, "sourceID": row.sourceId,
            "sourceName": row.sourceName,
        ])
    }

    /// True when the weigh-in this reading belongs to was deleted in Trim. One
    /// kind can arrive long after the other, as when access to body fat is
    /// allowed later. It then follows the reading that was deleted.
    private static func isOfDeletedWeighIn(_ row: WeightReading, _ db: Database) throws -> Bool {
        let statement = try db.cachedStatement(sql: """
            SELECT EXISTS (
                SELECT 1 FROM weight_deleted
                WHERE kind <> ? AND source_id = ? AND abs(taken_at - ?) < ?)
            """)
        return try Bool.fetchOne(
            statement, arguments: [row.kind.rawValue, row.sourceId, row.takenAt, WeighIn.sameTime]) ?? false
    }

    /// The row to add for a reading from Health.
    private static func row(for reading: HealthReading, now: Date) -> WeightReading {
        WeightReading(
            kind: reading.kind, value: reading.value, date: reading.date,
            takenAt: reading.takenAt.timeIntervalSince1970, utcOffset: reading.utcOffset,
            createdAt: now.timeIntervalSince1970, healthUuid: reading.id.uuidString, sourceId: reading.sourceID,
            sourceName: reading.sourceName)
    }

    // MARK: Settings

    /// Off keeps every reading and both bookmarks.
    func setWeightEnabled(_ enabled: Bool) throws {
        try writer.write { db in try AppSettings.write(db, key: .weightEnabled, value: enabled ? "1" : "0") }
    }

    func setBodyFatEnabled(_ enabled: Bool) throws {
        try writer.write { db in try AppSettings.write(db, key: .bodyFatEnabled, value: enabled ? "1" : "0") }
    }

    /// Off also deletes both bookmarks, so turning it on again reads the whole
    /// history. Readings already copied stay.
    func setWeightHealth(_ enabled: Bool) throws {
        try writer.write { db in
            try AppSettings.write(db, key: .weightHealth, value: enabled ? "1" : "0")
            if !enabled {
                for kind in WeightKind.allCases {
                    try AppSettings.delete(db, key: kind.anchorKey)
                }
            }
        }
    }

    /// Sets the day the change is measured from, or removes it with nil.
    func setWeightStart(_ date: LocalDate?) throws {
        try writer.write { db in
            if let date {
                try AppSettings.write(db, key: .weightStart, value: date.iso)
            } else {
                try AppSettings.delete(db, key: .weightStart)
            }
        }
    }

    // MARK: Goal weight and suggested calories

    /// Sets the goal weight in kg, or removes it with nil.
    func setGoalWeight(_ kg: Double?) throws {
        if let kg, !WeightKind.weight.isValid(kg) { throw AppDatabaseError.weightOutOfRange }
        try set(.goalWeight, to: kg.map { String($0) })
    }

    func setWeightPace(_ pace: WeightPace) throws {
        try set(.weightPace, to: pace.rawValue)
    }

    func setSex(_ sex: Sex?) throws {
        try set(.sex, to: sex?.rawValue)
    }

    func setBirthYear(_ year: Int?, today: LocalDate = .today()) throws {
        if let year, year < AppSettings.firstBirthYear || year > today.year {
            throw AppDatabaseError.birthYearOutOfRange
        }
        try set(.birthYear, to: year.map { String($0) })
    }

    /// Sets the height in cm, or removes it with nil.
    func setHeight(_ cm: Double?) throws {
        if let cm, !AppSettings.isValidHeight(cm) { throw AppDatabaseError.heightOutOfRange }
        try set(.heightCm, to: cm.map { String($0) })
    }

    func setActivityLevel(_ level: ActivityLevel?) throws {
        try set(.activityLevel, to: level?.rawValue)
    }

    func setSuggestWithBodyFat(_ enabled: Bool) throws {
        try set(.suggestWithBodyFat, to: enabled ? "1" : "0")
    }

    /// Writes a setting, or deletes it with nil.
    private func set(_ key: AppSettings.Key, to value: String?) throws {
        try writer.write { db in
            if let value {
                try AppSettings.write(db, key: key, value: value)
            } else {
                try AppSettings.delete(db, key: key)
            }
        }
    }
}
