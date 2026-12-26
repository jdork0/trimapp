import Foundation
import HealthKit

/// Reads daily step counts from Apple Health. It never writes to it.
struct HealthKitStepSource: StepSource {
    private let store = HKHealthStore()

    /// Apart from the workout types, for the reason `HealthKitWeightSource`
    /// gives.
    private static let type = HKQuantityType(.stepCount)

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func needsAccessRequest() async throws -> Bool {
        try await store.statusForAuthorizationRequest(toShare: [], read: [Self.type]) == .shouldRequest
    }

    func requestAccess() async throws {
        try await store.requestAuthorization(toShare: [], read: [Self.type])
    }

    /// Health works out the totals, because it counts steps that a phone and a
    /// watch both recorded once. Adding up samples would count them twice.
    func steps(from start: Date, to end: Date, excluding excluded: [DateInterval]) async throws -> [LocalDate: Int] {
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: Self.type, predicate: Self.predicate(from: start, to: end, excluding: excluded)),
            options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(day: 1))
        var days: [LocalDate: Int] = [:]
        // A sample that began the day before also gives that day a part.
        for day in try await query.result(for: store).statistics() where day.startDate >= start {
            guard let sum = day.sumQuantity() else { continue }
            days[.today(now: day.startDate)] = Int(sum.doubleValue(for: .count()).rounded())
        }
        return days
    }

    /// A sample that overlaps an excluded time at all is left out whole, so
    /// steps can be lost around a workout but never counted twice.
    static func predicate(from start: Date, to end: Date, excluding excluded: [DateInterval]) -> NSPredicate {
        NSCompoundPredicate(andPredicateWithSubpredicates:
            [HKQuery.predicateForSamples(withStart: start, end: end)]
            + excluded.map {
                NSCompoundPredicate(notPredicateWithSubpredicate:
                    HKQuery.predicateForSamples(withStart: $0.start, end: $0.end))
            })
    }
}
