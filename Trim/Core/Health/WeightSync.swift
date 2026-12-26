import Foundation

enum WeightSyncError: Error, LocalizedError {
    /// Deleted in Health too, or Trim can't read it: Health doesn't say which.
    case readingNotFound

    var errorDescription: String? {
        switch self {
        case .readingNotFound:
            "Apple Health doesn't have this reading any more, or Trim can't read it. Check Trim's access in iOS Settings > Privacy & Security > Health."
        }
    }
}

/// Copies weight and body fat from Apple Health, each with its own bookmark.
///
/// Apart from `HealthSync`, so that neither can stop the other. Unlike
/// workouts, readings have no start date: the whole history is copied. A
/// reading missing from Health's answer is never treated as deleted: without
/// access, Health answers as if it had none.
actor WeightSync {
    private let database: AppDatabase
    private let source: any WeightSource
    /// Identifies this phone (`HealthBookmark`).
    private let deviceID: @Sendable () async -> String?

    /// How far ahead of this phone's clock a reading may be. The bookmark moves
    /// past whatever is skipped, so without this a scale whose clock is a
    /// minute fast would lose weigh-ins for good.
    static let clockTolerance: TimeInterval = 3600

    init(database: AppDatabase, source: any WeightSource, deviceID: @escaping @Sendable () async -> String?) {
        self.database = database
        self.source = source
        self.deviceID = deviceID
    }

    /// False on a device without Apple Health.
    nonisolated var isAvailable: Bool { source.isAvailable }

    /// True when Weight and its Apple Health switch are on but this phone has
    /// never asked for access, as after importing a backup on a new phone.
    func needsAccess() async throws -> Bool {
        guard source.isAvailable, try database.weightSyncState(for: .weight) != nil else { return false }
        return try await source.needsAccessRequest()
    }

    /// Asks for access to both kinds, turns the switch on and syncs. When
    /// asking fails, the switch stays off.
    func turnOn(now: Date = .now) async throws {
        try await source.requestAccess()
        try database.setWeightHealth(true)
        // It is on now; a failed sync is tried again the next time Trim opens.
        try? await sync(now: now)
    }

    /// Asks for access on a new phone and syncs.
    func requestAccess() async throws {
        try await source.requestAccess()
        try? await sync()
    }

    /// Syncs weight, then body fat. A failure in one doesn't stop the other:
    /// the first error is thrown once both have run.
    func sync(now: Date = .now) async throws {
        guard source.isAvailable, try database.weightSyncState(for: .weight) != nil,
              try await !source.needsAccessRequest()
        else { return }
        let device = await deviceID()
        var failure: (any Error)?
        for kind in WeightKind.allCases {
            do {
                try await sync(kind, device: device, now: now)
            } catch {
                failure = failure ?? error
            }
        }
        if let failure { throw failure }
    }

    private func sync(_ kind: WeightKind, device: String?, now: Date) async throws {
        guard let state = try database.weightSyncState(for: kind) else { return }
        let changes = try await source.changes(
            of: kind, anchor: HealthBookmark.decode(state.anchor, device: device))
        // Nothing changed, or Trim can't read this kind: which one can't be
        // known. Moving on could skip those readings once access is allowed.
        guard !changes.isEmpty else { return }
        let latest = now.addingTimeInterval(Self.clockTolerance)
        try database.applyWeightChanges(
            changes.added.filter { kind.isValid($0.value) && $0.takenAt <= latest }, kind: kind,
            deleted: changes.deleted, newAnchor: device.map { HealthBookmark.encode(changes.anchor, device: $0) },
            expected: state, now: now)
    }

    /// Brings back a weigh-in deleted in Trim, read again from Health. A
    /// reading that Health doesn't return stays deleted.
    func restore(_ weighIn: DeletedWeighIn) async throws {
        var found: [HealthReading] = []
        for deleted in [weighIn.weight, weighIn.bodyFat] {
            guard let deleted, let id = UUID(uuidString: deleted.healthUuid) else { continue }
            found += try await source.readings(of: deleted.kind, ids: [id])
        }
        guard !found.isEmpty else { throw WeightSyncError.readingNotFound }
        try database.restoreReadings(found)
    }
}
