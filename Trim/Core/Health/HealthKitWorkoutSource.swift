import Foundation
import HealthKit

/// Reads workouts from Apple Health. It never writes to it.
struct HealthKitWorkoutSource: WorkoutSource {
    private let store = HKHealthStore()

    /// Adding a type here stops syncing until the user allows it, which
    /// Settings offers.
    private static let readTypes: Set<HKObjectType> = [
        .workoutType(), HKQuantityType(.activeEnergyBurned),
        HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceCycling),
    ]

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func needsAccessRequest() async throws -> Bool {
        try await store.statusForAuthorizationRequest(toShare: [], read: Self.readTypes) == .shouldRequest
    }

    func requestAccess() async throws {
        try await store.requestAuthorization(toShare: [], read: Self.readTypes)
    }

    func changes(since: Date, anchor: Data?) async throws -> WorkoutChanges {
        let query = HKAnchoredObjectQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: since, end: nil, options: .strictStartDate))],
            anchor: anchor.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: $0) })
        let result = try await query.result(for: store)
        return WorkoutChanges(
            added: result.addedSamples.map(Self.workout),
            deleted: result.deletedObjects.map(\.uuid),
            anchor: try NSKeyedArchiver.archivedData(withRootObject: result.newAnchor, requiringSecureCoding: true))
    }

    func workouts(ids: Set<UUID>) async throws -> [HealthWorkout] {
        let query = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForObjects(with: ids))], sortDescriptors: [])
        return try await query.result(for: store).map(Self.workout)
    }

    static func workout(_ workout: HKWorkout) -> HealthWorkout {
        // Some apps save only the workout's total, without the samples that
        // the statistics are made from.
        let energy = workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()
            ?? workout.totalEnergyBurned
        let source = workout.sourceRevision.source
        return HealthWorkout(
            id: workout.uuid,
            name: name(of: workout),
            sourceID: source.bundleIdentifier,
            sourceName: source.name,
            start: workout.startDate,
            end: workout.endDate,
            timeZone: (workout.metadata?[HKMetadataKeyTimeZone] as? String).flatMap(TimeZone.init(identifier:)),
            kcal: energy?.doubleValue(for: .kilocalorie()))
    }

    /// "Indoor Run (5.01km / 35:00)" for a run, walk, hike or ride, and the
    /// type's name for the rest.
    private static func name(of workout: HKWorkout) -> String {
        let (activity, distanceType): (String, HKQuantityTypeIdentifier)
        switch workout.workoutActivityType {
        case .running: (activity, distanceType) = ("Run", .distanceWalkingRunning)
        case .walking: (activity, distanceType) = ("Walk", .distanceWalkingRunning)
        case .hiking: (activity, distanceType) = ("Hike", .distanceWalkingRunning)
        case .cycling: (activity, distanceType) = ("Cycle", .distanceCycling)
        default: return name(of: workout.workoutActivityType)
        }
        let distance = workout.statistics(for: HKQuantityType(distanceType))?.sumQuantity() ?? workout.totalDistance
        return WorkoutTitle.title(
            activity,
            // A hike is always outdoors, so saying it adds nothing.
            indoor: workout.workoutActivityType == .hiking
                ? nil : workout.metadata?[HKMetadataKeyIndoorWorkout] as? Bool,
            kilometers: distance?.doubleValue(for: .meterUnit(with: .kilo)),
            // Without pauses.
            seconds: workout.duration)
    }

    /// HealthKit has no names to show for its workout types.
    private static func name(of type: HKWorkoutActivityType) -> String {
        switch type {
        case .swimming: "Swimming"
        case .rowing: "Rowing"
        case .elliptical: "Elliptical"
        case .stairClimbing, .stairs, .stepTraining: "Stairs"
        case .highIntensityIntervalTraining: "HIIT"
        case .traditionalStrengthTraining, .functionalStrengthTraining: "Strength training"
        case .coreTraining: "Core training"
        case .crossTraining: "Cross training"
        case .mixedCardio: "Mixed cardio"
        case .kickboxing: "Kickboxing"
        case .boxing: "Boxing"
        case .yoga: "Yoga"
        case .pilates: "Pilates"
        case .barre: "Barre"
        case .cardioDance, .socialDance: "Dance"
        case .flexibility: "Flexibility"
        case .mindAndBody: "Mind and body"
        case .cooldown: "Cooldown"
        case .crossCountrySkiing: "Cross-country skiing"
        case .downhillSkiing: "Downhill skiing"
        case .snowboarding: "Snowboarding"
        case .skatingSports: "Skating"
        case .hockey: "Hockey"
        case .soccer: "Soccer"
        case .basketball: "Basketball"
        case .tennis: "Tennis"
        case .golf: "Golf"
        case .paddleSports: "Paddling"
        case .climbing: "Climbing"
        default: "Workout"
        }
    }
}
