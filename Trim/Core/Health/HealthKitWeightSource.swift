import Foundation
import HealthKit

/// Reads weight and body fat from Apple Health. It never writes to it.
struct HealthKitWeightSource: WeightSource {
    private let store = HKHealthStore()

    /// Apart from the workout types: iOS answers for all the types in a request
    /// together, so adding these there would stop workouts until the user
    /// allowed access again.
    private static let readTypes = Set<HKObjectType>(WeightKind.allCases.map(type))

    private static func type(_ kind: WeightKind) -> HKQuantityType {
        switch kind {
        case .weight: HKQuantityType(.bodyMass)
        case .bodyFat: HKQuantityType(.bodyFatPercentage)
        }
    }

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func needsAccessRequest() async throws -> Bool {
        try await store.statusForAuthorizationRequest(toShare: [], read: Self.readTypes) == .shouldRequest
    }

    func requestAccess() async throws {
        try await store.requestAuthorization(toShare: [], read: Self.readTypes)
    }

    func changes(of kind: WeightKind, anchor: Data?) async throws -> ReadingChanges {
        let query = HKAnchoredObjectQueryDescriptor(
            predicates: [.quantitySample(type: Self.type(kind))],
            anchor: anchor.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: $0) })
        let result = try await query.result(for: store)
        return ReadingChanges(
            added: result.addedSamples.map { Self.reading($0, kind: kind) },
            deleted: result.deletedObjects.map(\.uuid),
            anchor: try NSKeyedArchiver.archivedData(withRootObject: result.newAnchor, requiringSecureCoding: true))
    }

    func readings(of kind: WeightKind, ids: Set<UUID>) async throws -> [HealthReading] {
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: Self.type(kind), predicate: HKQuery.predicateForObjects(with: ids))],
            sortDescriptors: [])
        return try await query.result(for: store).map { Self.reading($0, kind: kind) }
    }

    static func reading(_ sample: HKQuantitySample, kind: WeightKind) -> HealthReading {
        let value = switch kind {
        case .weight: sample.quantity.doubleValue(for: .gramUnit(with: .kilo))
        // Health's percentages run from 0 to 1.
        case .bodyFat: sample.quantity.doubleValue(for: .percent()) * 100
        }
        let source = sample.sourceRevision.source
        return HealthReading(
            id: sample.uuid,
            kind: kind,
            value: value,
            sourceID: source.bundleIdentifier,
            sourceName: source.name,
            takenAt: sample.startDate,
            timeZone: (sample.metadata?[HKMetadataKeyTimeZone] as? String).flatMap(TimeZone.init(identifier:)))
    }
}
