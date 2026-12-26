import XCTest
@testable import Trim

final class SlotTests: XCTestCase {
    private func hiding(_ hidden: Set<Slot>, in slots: MealSlots = .defaults) -> MealSlots {
        MealSlots(all: slots.all.map { slot in
            var slot = slot
            slot.hidden = hidden.contains(slot.slot)
            return slot
        })
    }

    func testSuggestedSlotOnEachSideOfEveryBoundary() {
        let expected: [(hour: Int, slot: Slot)] = [
            (0, .snacks), (3, .snacks),
            (4, .breakfast), (10, .breakfast),
            (11, .lunch), (15, .lunch),
            (16, .dinner), (20, .dinner),
            (21, .snacks), (23, .snacks),
        ]
        for (hour, slot) in expected {
            XCTAssertEqual(MealSlots.defaults.suggested(hour: hour), slot, "hour \(hour)")
        }
    }

    func testHiddenSuggestionFallsBackToTheFirstVisibleSlot() {
        let slots = hiding([.breakfast])
        XCTAssertEqual(slots.suggested(hour: 8), .lunch)
        XCTAssertEqual(slots.suggested(hour: 18), .dinner)
    }

    func testCustomSlotIsSuggestedWhenEveryBuiltInIsHidden() {
        var slots = hiding([.breakfast, .lunch, .dinner, .snacks])
        let brunch = MealSlot(slot: Slot(rawValue: "brunch-key"), name: "Brunch", sortOrder: 4, hidden: false)
        slots.all.append(brunch)
        for hour in 0..<24 {
            XCTAssertEqual(slots.suggested(hour: hour), brunch.slot, "hour \(hour)")
        }
    }

    func testPickerKeepsTheEntrysHiddenSlot() {
        let slots = hiding([.lunch, .snacks])
        XCTAssertEqual(slots.pickerChoices(keeping: .breakfast).map(\.slot), [.breakfast, .dinner])
        XCTAssertEqual(slots.pickerChoices(keeping: .lunch).map(\.slot), [.breakfast, .lunch, .dinner])
        // A drink with no slot keeps nothing extra.
        XCTAssertEqual(slots.pickerChoices(keeping: nil).map(\.slot), [.breakfast, .dinner])
    }

    func testCopySourceChoicesKeepTheSelection() {
        let slots = hiding([.lunch])
        // Hidden Lunch is offered on a day where it has entries or drinks.
        XCTAssertEqual(
            slots.copySourceChoices(used: [.lunch], selection: .breakfast).map(\.slot),
            [.breakfast, .lunch, .dinner, .snacks])
        // On a day without, only as the current selection, at the end.
        XCTAssertEqual(
            slots.copySourceChoices(used: [], selection: .lunch).map(\.slot),
            [.breakfast, .dinner, .snacks, .lunch])
        XCTAssertEqual(
            slots.copySourceChoices(used: [], selection: .dinner).map(\.slot),
            [.breakfast, .dinner, .snacks])
        // A selection that isn't a slot at all is still listed, by its key.
        let gone = Slot(rawValue: "gone")
        XCTAssertEqual(slots.copySourceChoices(used: [], selection: gone).last?.name, "gone")
    }

    func testDaySlotsShowHiddenSlotsOnlyWithEntriesAndUnknownKeysLast() {
        let slots = hiding([.lunch])
        XCTAssertEqual(slots.daySlots(used: []).map(\.slot), [.breakfast, .dinner, .snacks])

        let unknown = Slot(rawValue: "gone")
        let shown = slots.daySlots(used: [.lunch, unknown])
        XCTAssertEqual(shown.map(\.slot), [.breakfast, .lunch, .dinner, .snacks, unknown])
        XCTAssertEqual(shown.map(\.name), ["Breakfast", "Lunch", "Dinner", "Snacks", "gone"])
        XCTAssertEqual(shown.map(\.hidden), [false, true, false, false, true])
        XCTAssertEqual(slots.name(of: unknown), "gone")
    }
}
