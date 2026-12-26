import HealthKit
import XCTest
@testable import Trim

/// The initializer is deprecated, but `HKWorkoutBuilder` needs access to
/// Health.
@available(iOS, deprecated: 17)
final class HealthKitWorkoutSourceTests: XCTestCase {
    private func name(
        _ type: HKWorkoutActivityType, indoor: Bool? = nil, meters: Double? = nil, minutes: Double = 35,
        pause: ClosedRange<Double>? = nil
    ) -> String {
        let start = HealthFixtures.start
        let events = pause.map {
            [HKWorkoutEvent(
                type: .pause, dateInterval: DateInterval(start: start.addingTimeInterval($0.lowerBound * 60), duration: 0),
                metadata: nil),
             HKWorkoutEvent(
                type: .resume, dateInterval: DateInterval(start: start.addingTimeInterval($0.upperBound * 60), duration: 0),
                metadata: nil)]
        }
        return HealthKitWorkoutSource.workout(HKWorkout(
            activityType: type, start: start, end: start.addingTimeInterval(minutes * 60), workoutEvents: events,
            totalEnergyBurned: nil, totalDistance: meters.map { HKQuantity(unit: .meter(), doubleValue: $0) },
            metadata: indoor.map { [HKMetadataKeyIndoorWorkout: $0] })).name
    }

    private func km(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(2))) }

    func testRunsWalksAndRidesShowPlaceDistanceAndTime() {
        XCTAssertEqual(name(.running, indoor: true, meters: 5010), "Indoor Run (\(km(5.01))km / 35:00)")
        XCTAssertEqual(name(.walking, indoor: false, meters: 3210), "Outdoor Walk (\(km(3.21))km / 35:00)")
        XCTAssertEqual(name(.cycling, indoor: false, meters: 20_250), "Outdoor Cycle (\(km(20.25))km / 35:00)")
        XCTAssertEqual(name(.running, meters: 5010), "Run (\(km(5.01))km / 35:00)")
        XCTAssertEqual(name(.running, indoor: true), "Indoor Run (35:00)")
    }

    func testAHikeNeverSaysWhere() {
        XCTAssertEqual(name(.hiking, indoor: false, meters: 8120), "Hike (\(km(8.12))km / 35:00)")
    }

    func testPausesAreNotCounted() {
        XCTAssertEqual(name(.running, meters: 5010, minutes: 40, pause: 10...15), "Run (\(km(5.01))km / 35:00)")
    }

    func testOtherWorkoutsKeepTheirName() {
        XCTAssertEqual(name(.highIntensityIntervalTraining, indoor: true, meters: 900), "HIIT")
        XCTAssertEqual(name(.rowing, indoor: true, meters: 5000), "Rowing")
    }
}
