import XCTest
@testable import Trim

final class SharedItemTests: XCTestCase {
    private func food(
        name: String = "Egg", barcode: String? = nil, basis: Basis = .g, kcal: Double = 155,
        portions: [PortionValue] = [PortionValue(label: "1 large", amount: 50)]
    ) -> SharedFood {
        SharedFood(
            name: name, brand: nil, source: .manual, barcode: barcode, cnfID: nil, basis: basis, servingLabel: nil,
            nutrients: Nutrients(kcal: kcal, protein: 13), portions: portions)
    }

    private func entry(_ item: SharedItem, _ quantity: Double = 100, _ unit: String = "base", portion: String? = nil) -> SharedEntry {
        SharedEntry(item: item, quantity: quantity, unit: unit, portion: portion)
    }

    private func recipe(servings: Double = 2, _ items: [SharedEntry]? = nil) -> SharedGroup {
        SharedGroup(name: "Omelette", servings: servings, items: items ?? [entry(.food(food()))])
    }

    private func assertRefused(
        _ item: SharedItem, _ expected: SharedItemError, line: UInt = #line
    ) throws {
        XCTAssertThrowsError(try item.data(), line: line) { XCTAssertEqual($0 as? SharedItemError, expected, line: line) }
        // The same contents in a file, which skips the check made by `data`.
        let encoder = JSONEncoder()
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(item)) as? [String: Any])
        object["version"] = 1
        let data = try JSONSerialization.data(withJSONObject: object)
        XCTAssertThrowsError(try SharedItem(data: data), line: line) {
            XCTAssertEqual($0 as? SharedItemError, .damaged, line: line)
        }
    }

    // MARK: The file

    /// Files like this one are already on people's phones. If this fails,
    /// don't change the fixture.
    func testASavedVersion1FileStillOpens() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "v1", withExtension: "trimfood"))
        let item = try SharedItem(data: Data(contentsOf: url))
        XCTAssertEqual(item.kind, "Meal")
        XCTAssertEqual(item.items.map(\.item.name), ["Apple", "Pancakes"])
        XCTAssertEqual(item.items.map(\.item.kind), ["Food", "Recipe"])
        XCTAssertEqual(item.items.map(\.amountText), ["1.5 × 1 medium", "2 × serving"])

        guard case .food(let apple) = item.items[0].item, case .group(let pancakes) = item.items[1].item else {
            return XCTFail("Wrong kinds")
        }
        XCTAssertEqual(apple.cnfID, 1001)
        XCTAssertEqual(apple.source, .cnf)
        XCTAssertEqual(apple.nutrients, Nutrients(
            kcal: 52, protein: 0.3, fat: 0.2, carbs: 14, saturatedFat: 0.1, transFat: 0, cholesterol: 0, sodium: 1,
            fibre: 2.4, sugars: 10, potassium: 107, calcium: 6, iron: 0.12, vitaminA: 3, vitaminD: 0, vitaminC: 4.6,
            folate: 3, vitaminB12: 0))
        guard case .food(let milk) = pancakes.items[0].item, case .food(let mix) = pancakes.items[1].item else {
            return XCTFail("Wrong kinds")
        }
        XCTAssertEqual(milk.barcode, "0012345678905")
        XCTAssertEqual(milk.basis, .ml)
        XCTAssertEqual(mix.servingLabel, "1 bag")
        XCTAssertEqual(pancakes.nutrients.kcal, 250, "(100 + 900) / 4")
        XCTAssertEqual(item.nutrients.kcal, 52 * 1.5 * 1.82 + 500, accuracy: 1e-9)

        XCTAssertEqual(try SharedItem(data: item.data()), item)
    }

    func testDamagedAndNewerFiles() throws {
        func error(_ text: String) -> SharedItemError? {
            do {
                _ = try SharedItem(data: Data(text.utf8))
                return nil
            } catch {
                return error as? SharedItemError
            }
        }
        XCTAssertEqual(error(""), .damaged)
        XCTAssertEqual(error("SQLite format 3"), .damaged)
        XCTAssertEqual(error(#"{"version":1}"#), .damaged)
        XCTAssertEqual(error(#"{"version":0,"food":{}}"#), .damaged)
        // A newer version's contents may be unreadable here.
        XCTAssertEqual(error(#"{"version":2,"plan":[]}"#), .newerVersion)
        let good = try SharedItem.food(food()).data()
        XCTAssertThrowsError(try SharedItem(data: good.dropLast(5)))
        XCTAssertThrowsError(try SharedItem(data: good + Data(repeating: 32, count: SharedItem.maxBytes)))
    }

    func testUnsafeValuesAreRefusedWhenMakingAndReading() throws {
        try assertRefused(.food(food(name: "  ")), .notAllowed(name: "  "))
        let long = String(repeating: "a", count: 201)
        try assertRefused(.food(food(name: long)), .notAllowed(name: long))
        try assertRefused(.food(food(barcode: "123")), .notAllowed(name: "Egg"))
        try assertRefused(.food(food(barcode: "٠٠١٢٣٤٥٦٧٨٩٠٥")), .notAllowed(name: "Egg"))
        for kcal in [-1, 1_000_001, .infinity, .nan] {
            try assertRefused(.food(food(kcal: kcal)), .notAllowed(name: "Egg"))
        }
        try assertRefused(.food(food(portions: [PortionValue(label: "none", amount: 0)])), .notAllowed(name: "Egg"))
    }

    func testMealsAndRecipesAreChecked() throws {
        let egg = SharedItem.food(food())
        try assertRefused(.group(recipe([])), .empty(name: "Omelette"))
        try assertRefused(.group(recipe([entry(egg, 0)])), .notAllowed(name: "Egg"))
        try assertRefused(.group(recipe(servings: 0)), .notAllowed(name: "Omelette"))
        // Passes the check on servings alone, but one serving is far too big.
        try assertRefused(.group(recipe(servings: 1e-300)), .notAllowed(name: "Omelette"))
        try assertRefused(.group(recipe([entry(egg, 1, "serving")])), .unavailable(name: "Egg", group: "Omelette"))
        try assertRefused(.group(recipe([entry(egg, 1, "cup")])), .unavailable(name: "Egg", group: "Omelette"))
        try assertRefused(
            .group(recipe([entry(egg, 1, "portion", portion: "1 small")])), .unavailable(name: "Egg", group: "Omelette"))
        // A recipe in a recipe, and a meal in a meal.
        try assertRefused(.group(recipe([entry(.group(recipe()), 1, "serving")])), .damaged)
        let meal = SharedGroup(name: "Brunch", servings: nil, items: [entry(egg)])
        try assertRefused(.group(SharedGroup(name: "Day", servings: nil, items: [entry(.group(meal), 1, "serving")])), .damaged)
        // The limit counts the ingredients inside a meal's recipes.
        let big = recipe(Array(repeating: entry(egg), count: 100))
        let items = Array(repeating: entry(.group(big), 1, "serving"), count: 2)
        try assertRefused(.group(SharedGroup(name: "Feast", servings: nil, items: items)), .tooManyItems)
    }

    func testEachTextAndNumberIsChecked() throws {
        let long = String(repeating: "a", count: 201)
        let changes: [(inout SharedFood) -> Void] = [
            { $0.brand = long },
            { $0.servingLabel = long },
            { $0.portions = [PortionValue(label: long, amount: 50)] },
            { $0.portions = [PortionValue(label: " ", amount: 50)] },
            { $0.portions = [PortionValue(label: "1 large", amount: 1_000_001)] },
            { $0.nutrients.protein = -1 },
            { $0.nutrients.sodium = 1_000_001 },
            { $0.nutrients.vitaminB12 = .infinity },
        ]
        for change in changes {
            var egg = food()
            change(&egg)
            try assertRefused(.food(egg), .notAllowed(name: "Egg"))
        }

        let empty = SharedItem.food(food(kcal: 0))
        try assertRefused(.group(recipe([entry(empty, 1_000_001)])), .notAllowed(name: "Egg"))
        try assertRefused(.group(recipe(servings: 1_000_001)), .notAllowed(name: "Omelette"))
        // 1,800,000 for the item, but only 900,000 for one serving.
        let huge = SharedItem.food(food(kcal: 900_000))
        try assertRefused(.group(recipe([entry(huge, 200)])), .notAllowed(name: "Egg"))
    }

    func testTheLimitsThemselvesAreAllowed() throws {
        let text = String(repeating: "a", count: 200)
        var egg = food(name: text, kcal: 1_000_000, portions: [PortionValue(label: text, amount: 1_000_000)])
        egg.brand = text
        egg.servingLabel = text
        egg.nutrients.sodium = 1_000_000
        XCTAssertEqual(try SharedItem(data: SharedItem.food(egg).data()), .food(egg))

        let full = SharedItem.group(recipe(Array(repeating: entry(.food(food())), count: 200)))
        XCTAssertEqual(try SharedItem(data: full.data()), full)
        try assertRefused(.group(recipe(Array(repeating: entry(.food(food())), count: 201))), .tooManyItems)
    }

    /// Reading one uses more of the stack at each level, and running out
    /// would crash Trim. Threads other than the main one have 512 KB.
    func testADeeplyNestedFileIsRefusedWithoutCrashing() {
        let depth = 165
        let open = #"{"quantity":1,"unit":"serving","recipe":{"name":"a","servings":1,"items":["#
        let text = #"{"version":1,"meal":{"name":"a","items":["# + String(repeating: open, count: depth)
            + String(repeating: "]}}", count: depth) + "]}}"
        XCTAssertNoThrow(try JSONSerialization.jsonObject(with: Data(text.utf8)), "The file is valid JSON")

        let done = expectation(description: "Read")
        let thread = Thread {
            do {
                _ = try SharedItem(data: Data(text.utf8))
                XCTFail("Should be refused")
            } catch {
                XCTAssertEqual(error as? SharedItemError, .damaged)
            }
            done.fulfill()
        }
        thread.stackSize = 512 * 1024
        thread.start()
        wait(for: [done], timeout: 10)
    }

    // MARK: Files on disk

    func testOnlyACopyMadeForTrimIsDeletedAfterReading() throws {
        let manager = FileManager.default
        let home = manager.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? manager.removeItem(at: home) }
        func file(_ folder: String, _ data: Data) throws -> URL {
            let folder = home.appending(path: folder)
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: "egg.trimfood")
            try data.write(to: url)
            return url
        }
        let app = home.appending(path: "app")
        let data = try SharedItem.food(food()).data()

        for folder in ["app/tmp/ca.dotjason.Trim-Inbox", "app/Documents/Inbox"] {
            let copy = try file(folder, data)
            XCTAssertEqual(try SharedItemFile.open(copy, home: app).name, "Egg")
            XCTAssertFalse(manager.fileExists(atPath: copy.path))
        }
        let damaged = try file("app/Documents/Inbox", Data("no".utf8))
        XCTAssertThrowsError(try SharedItemFile.open(damaged, home: app))
        XCTAssertFalse(manager.fileExists(atPath: damaged.path))

        // The person's own files, one of them in a folder with that name.
        for folder in ["files", "files/Inbox"] {
            let original = try file(folder, data)
            XCTAssertEqual(try SharedItemFile.open(original, home: app).name, "Egg")
            XCTAssertTrue(manager.fileExists(atPath: original.path))
        }
    }

    func testFileNames() throws {
        XCTAssertEqual(SharedItemFile.fileName("Mac & cheese"), "Mac & cheese")
        XCTAssertEqual(SharedItemFile.fileName("1/2 cup: oats\n"), "1-2 cup- oats-")
        XCTAssertEqual(SharedItemFile.fileName("../x"), "-x")
        XCTAssertEqual(SharedItemFile.fileName("..."), "Trim item")
        XCTAssertLessThanOrEqual(SharedItemFile.fileName(String(repeating: "👨‍👩‍👧‍👦", count: 80)).utf8.count, 200)

        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = try SharedItemFile.write(.food(food()), in: folder)
        XCTAssertEqual(url.lastPathComponent, "Egg.trimfood")
        let second = try SharedItemFile.write(.food(food(name: "Toast")), in: folder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "The last share's file goes")
        XCTAssertEqual(try SharedItem(data: SharedItemFile.read(second)).name, "Toast")
    }

    // MARK: The preview

    func testPreviewPageEscapesTheFilesText() throws {
        let item = SharedItem.group(recipe([entry(.food(food(name: "<img src=x> & \"egg\"")))]))
        let html = SharedItemPage.html(for: try item.data())
        XCTAssertTrue(html.contains("Omelette"))
        XCTAssertTrue(html.contains("&lt;img src=x&gt; &amp; &quot;egg&quot;"))
        XCTAssertFalse(html.contains("<img"))

        // As exact as in the app.
        let quarter = SharedItem.group(recipe(servings: 2.25))
        XCTAssertTrue(SharedItemPage.html(for: try quarter.data()).contains("Servings: \(Format.editable(2.25))<"))

        XCTAssertTrue(SharedItemPage.html(for: Data()).contains("damaged"))
        XCTAssertTrue(SharedItemPage.html(for: Data(#"{"version":9}"#.utf8)).contains("newer version"))
    }

    /// App Store Connect needs them to match.
    func testPreviewHasTheAppsVersionAndBuild() throws {
        let plugIns = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let preview = try XCTUnwrap(Bundle(url: plugIns.appending(path: "TrimPreview.appex")))
        for key in ["CFBundleShortVersionString", "CFBundleVersion"] {
            let value = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: key) as? String)
            XCTAssertEqual(preview.object(forInfoDictionaryKey: key) as? String, value, key)
        }
    }
}
