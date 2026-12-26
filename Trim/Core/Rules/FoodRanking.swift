import Foundation

/// A saved food with how recently and how often it was logged.
struct SavedFoodUse: Hashable, Identifiable, Sendable {
    var food: Food
    /// The local day of the newest entry's `created_at`: the day the food was
    /// last added, not the day it was logged for.
    var lastUsed: LocalDate?
    var useCount: Int

    var id: Int64? { food.id }
}

/// Matching, ordering and merging for food search. Views display the
/// results as they come and do no filtering or sorting of their own.
enum FoodRanking {
    private static let blind: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    // MARK: Saved foods

    /// Later `lastUsed` first, then higher `useCount`, then name. Foods never
    /// logged come last.
    static func sortSaved(_ foods: [SavedFoodUse]) -> [SavedFoodUse] {
        foods.sorted { a, b in
            switch (a.lastUsed, b.lastUsed) {
            case let (x?, y?) where x != y:
                return x > y
            case (.some, nil):
                return true
            case (nil, .some):
                return false
            default:
                break
            }
            if a.useCount != b.useCount {
                return a.useCount > b.useCount
            }
            return a.food.name.localizedStandardCompare(b.food.name) == .orderedAscending
        }
    }

    /// True when every word of the query appears in the name or the brand,
    /// in any order, compared case- and diacritic-blind. An empty query
    /// matches everything.
    static func matches(name: String, brand: String?, query: String) -> Bool {
        query.split(whereSeparator: \.isWhitespace).allSatisfy { word in
            name.range(of: word, options: blind) != nil
                || brand?.range(of: word, options: blind) != nil
        }
    }

    // MARK: CNF results

    /// A stable sort, so ties keep the `bm25` order. Keys, in order: an alias
    /// hit for the whole query; the name's first word equal to the first
    /// query word; the name's first word starting with it; the name holding
    /// the whole word "raw"; the shorter name.
    static func rankCNF(results: [CNFFood], query: String) -> [CNFFood] {
        let firstQueryWord = words(query).first ?? ""
        let keyed = results.enumerated().map { index, food in
            let nameWords = words(food.name)
            let firstNameWord = nameWords.first ?? ""
            return (
                food: food,
                index: index,
                keys: [
                    food.viaAlias,
                    !firstQueryWord.isEmpty && firstNameWord == firstQueryWord,
                    !firstQueryWord.isEmpty && firstNameWord.hasPrefix(firstQueryWord),
                    nameWords.contains("raw"),
                ],
                length: food.name.count)
        }
        return keyed.sorted { a, b in
            for (x, y) in zip(a.keys, b.keys) where x != y {
                return x
            }
            if a.length != b.length {
                return a.length < b.length
            }
            return a.index < b.index
        }
        .map(\.food)
    }

    /// Builds the two search groups. A CNF result that is already saved
    /// leaves the CNF group, and its saved food joins the saved group.
    static func merge(
        saved: [SavedFoodUse],
        cnf: [CNFFood],
        savedByCNFID: [Int: SavedFoodUse]
    ) -> (saved: [SavedFoodUse], cnf: [CNFFood]) {
        var savedGroup = saved
        var cnfGroup: [CNFFood] = []
        for result in cnf {
            if let match = savedByCNFID[result.id] {
                if !savedGroup.contains(where: { $0.food.id == match.food.id }) {
                    savedGroup.append(match)
                }
            } else {
                cnfGroup.append(result)
            }
        }
        return (sortSaved(savedGroup), cnfGroup)
    }

    /// The text before the first comma: "Apple, raw, with skin" gives "Apple".
    static func suggestedShortName(cnfName: String) -> String {
        let head = cnfName.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        let trimmed = head.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? cnfName : trimmed
    }

    // MARK: Helpers

    /// Lower-cased, accent-free words split on spaces and commas.
    private static func words(_ text: String) -> [String] {
        text.folding(options: blind, locale: nil)
            .split { $0 == "," || $0.isWhitespace }
            .map(String.init)
    }
}
