import Foundation
@testable import Trim

/// The saved Open Food Facts v3 replies in `Fixtures/off/`.
///
/// `per100g.json` (Kraft Smooth Peanut Butter) and `not_found.json` are real
/// replies saved on 2026-12-07. The others are hand-edited, because none of
/// the three products checked shows their case:
/// - `kj_only.json`: the oatmeal reply with every `energy-kcal` key removed;
/// - `per_serving_only.json`: the sandwich reply with only `_serving` keys;
/// - `missing_macros.json`: the oatmeal reply without fat and carbohydrates;
/// - `no_energy.json`: the sandwich reply with every energy key removed;
/// - `estimated_only.json`: the oatmeal reply with energy moved to
///   `nutriments_estimated`;
/// - `numbers_as_text.json`: the oatmeal reply with numbers as text, a
///   decimal comma, and `fat_100g` as a JSON object;
/// - `per100ml.json`: a made-up drink in the peanut butter reply's shape.
enum OFFFixtures {
    static func data(_ name: String) throws -> Data {
        let bundle = Bundle(for: Marker.self)
        // Test resources may be copied flat to the bundle root.
        guard let url = bundle.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/off")
            ?? bundle.url(forResource: name, withExtension: "json")
        else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "\(name).json"])
        }
        return try Data(contentsOf: url)
    }

    static func product(_ name: String) throws -> OFFProduct {
        let reply = try JSONDecoder().decode(OFFResponse.self, from: data(name))
        guard let product = reply.product else {
            throw CocoaError(.coderValueNotFound, userInfo: [NSDebugDescriptionErrorKey: "\(name) has no product"])
        }
        return product
    }

    private final class Marker {}
}
