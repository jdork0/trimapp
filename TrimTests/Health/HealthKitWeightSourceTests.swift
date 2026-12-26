import HealthKit
import XCTest
@testable import Trim

/// A wrong unit can give a believable number, such as pounds taken as kg.
final class HealthKitWeightSourceTests: XCTestCase {
    private func reading(
        _ kind: WeightKind, _ value: Double, _ unit: HKUnit, metadata: [String: Any]? = nil
    ) -> HealthReading {
        let type = switch kind {
        case .weight: HKQuantityType(.bodyMass)
        case .bodyFat: HKQuantityType(.bodyFatPercentage)
        }
        return HealthKitWeightSource.reading(
            HKQuantitySample(
                type: type, quantity: HKQuantity(unit: unit, doubleValue: value), start: HealthFixtures.start,
                end: HealthFixtures.start.addingTimeInterval(5), metadata: metadata),
            kind: kind)
    }

    func testWeightIsInKilograms() {
        let kilograms = reading(.weight, 82.4, .gramUnit(with: .kilo))
        XCTAssertEqual(kilograms.kind, .weight)
        XCTAssertEqual(kilograms.value, 82.4, accuracy: 0.000001)
        XCTAssertEqual(kilograms.takenAt, HealthFixtures.start)
        XCTAssertEqual(reading(.weight, 180, .pound()).value, 81.646627, accuracy: 0.00001)
    }

    func testBodyFatIsAPercentageUpTo100() {
        let bodyFat = reading(.bodyFat, 0.213, .percent())
        XCTAssertEqual(bodyFat.kind, .bodyFat)
        XCTAssertEqual(bodyFat.value, 21.3, accuracy: 0.000001)
    }

    func testTheTimeZoneComesFromTheMetadata() {
        let tokyo = reading(.weight, 80, .gramUnit(with: .kilo), metadata: [HKMetadataKeyTimeZone: "Asia/Tokyo"])
        XCTAssertEqual(tokyo.timeZone, TimeZone(identifier: "Asia/Tokyo"))
        XCTAssertEqual(tokyo.date, LocalDate(year: 2026, month: 12, day: 9), "03:00 there")
        XCTAssertNil(reading(.weight, 80, .gramUnit(with: .kilo)).timeZone)
    }
}
