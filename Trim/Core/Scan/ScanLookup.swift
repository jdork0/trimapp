import Foundation

/// What a scan leads to.
enum ScanOutcome: Sendable {
    /// The barcode is already saved; no network call was made.
    case saved(Food)
    /// Open Food Facts has the product; the form opens to confirm it.
    case newProduct(FoodDraft)
    /// Not on Open Food Facts. `name` and `brand` are set only when it had
    /// the product but no energy value.
    case notFound(barcode: String, name: String?, brand: String?)
    case networkError(barcode: String)
    /// An in-store price or weight label; no barcode is kept.
    case inStore
    /// Keep scanning.
    case invalid
}

enum RefreshOutcome: Sendable {
    case found(FoodDraft)
    case notFound
    case networkError
}

/// One Open Food Facts search result.
enum OFFSearchHit: Hashable, Identifiable, Sendable {
    /// Its barcode is already saved.
    case saved(Food)
    /// Not saved yet; the form opens to confirm it.
    case new(FoodDraft)

    /// The barcode key, unique within one search.
    var id: String {
        switch self {
        case .saved(let food): food.barcode ?? ""
        case .new(let draft): draft.barcode ?? ""
        }
    }
}

enum OFFSearchOutcome: Sendable {
    case found([OFFSearchHit])
    case busy
    case networkError
}

/// The scan flow, with no UI: normalizer, local lookup, the offline copy
/// of Open Food Facts, the live API and mapper.
struct ScanLookup: Sendable {
    let database: AppDatabase
    let lookup: any OFFLookup
    /// The bundled products sold in Canada; nil when the file is missing.
    let offline: OFFDatabase?

    init(database: AppDatabase, lookup: any OFFLookup, offline: OFFDatabase? = nil) {
        self.database = database
        self.lookup = lookup
        self.offline = offline
    }

    /// A saved food first, then the offline copy, then the live API. Nothing
    /// is cached, so Retry after a network error asks again.
    func resolve(raw: String, symbology: Symbology?) async -> ScanOutcome {
        let key: String
        switch BarcodeNormalizer.normalize(raw, symbology: symbology) {
        case .invalid:
            return .invalid
        case .inStore:
            return .inStore
        case .product(let normalized):
            key = normalized
        }

        if let saved = try? database.food(barcode: key) {
            return .saved(saved)
        }

        if let product = try? offline?.product(barcode: key),
           let draft = OFFMapper.draft(from: product, barcode: key) {
            return .newProduct(draft)
        }

        switch await lookup.product(code: key) {
        case .found(let product):
            if let draft = OFFMapper.draft(from: product, barcode: key) {
                return .newProduct(draft)
            }
            return .notFound(
                barcode: key, name: product.productName?.trimmed.nonEmpty, brand: OFFMapper.firstBrand(product.brands))
        case .notFound:
            return .notFound(barcode: key, name: nil, brand: nil)
        case .networkError:
            return .networkError(barcode: key)
        }
    }

    /// Searches the live Open Food Facts API by name, with `hits(from:)`.
    func search(text: String) async -> OFFSearchOutcome {
        switch await lookup.search(text: text) {
        case .busy:
            return .busy
        case .networkError:
            return .networkError
        case .found(let products):
            return .found(hits(from: products))
        }
    }

    /// Searches the offline copy by name, with `hits(from:)`. Empty when
    /// there is no offline copy or it can't be read.
    func searchOffline(text: String) async -> [OFFSearchHit] {
        guard let offline, let products = try? await offline.search(text) else { return [] }
        return hits(from: products)
    }

    /// Each product's barcode goes through the normalizer, as a scan's
    /// would; a product whose barcode isn't a product key, that has no name
    /// or no energy, or that repeats a key is left out. A product already
    /// saved is returned as the saved food.
    private func hits(from products: [OFFProduct]) -> [OFFSearchHit] {
        var seen: Set<String> = []
        var hits: [OFFSearchHit] = []
        for product in products {
            guard let code = product.code,
                  case .product(let key) = BarcodeNormalizer.normalize(code, symbology: nil),
                  seen.insert(key).inserted
            else { continue }
            if let saved = try? database.food(barcode: key) {
                hits.append(.saved(saved))
            } else if let draft = OFFMapper.draft(from: product, barcode: key), !draft.name.isEmpty {
                hits.append(.new(draft))
            }
        }
        return hits
    }

    /// "Refresh from Open Food Facts" for a saved key. Never reads or
    /// writes the database. A product with no energy counts as not found.
    func refresh(key: String) async -> RefreshOutcome {
        switch await lookup.product(code: key) {
        case .found(let product):
            guard let draft = OFFMapper.draft(from: product, barcode: key) else { return .notFound }
            return .found(draft)
        case .notFound:
            return .notFound
        case .networkError:
            return .networkError
        }
    }
}
