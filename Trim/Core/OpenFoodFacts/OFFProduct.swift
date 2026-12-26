import Foundation

/// A number that may arrive as a JSON number or as text with `.` or `,` as
/// the decimal mark. Anything else (missing, empty, `"~"`, an object, an
/// array, a boolean, null) is nil, so a change in the reply never fails
/// decoding.
struct FlexibleDouble: Decodable, Hashable, Sendable {
    let value: Double?

    init(_ value: Double?) {
        self.value = value
    }

    init(from decoder: any Decoder) throws {
        guard let container = try? decoder.singleValueContainer() else {
            value = nil
            return
        }
        if let number = try? container.decode(Double.self) {
            value = number.isFinite ? number : nil
        } else if let text = try? container.decode(String.self) {
            value = Self.parse(text)
        } else {
            value = nil
        }
    }

    static func parse(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !trimmed.isEmpty, let number = Double(trimmed), number.isFinite else { return nil }
        return number
    }
}

/// Text that may arrive as a JSON string or number ("675" or 675).
struct FlexibleString: Decodable, Hashable, Sendable {
    let value: String?

    init(from decoder: any Decoder) throws {
        guard let container = try? decoder.singleValueContainer() else {
            value = nil
            return
        }
        if let text = try? container.decode(String.self) {
            value = text
        } else if let number = try? container.decode(Double.self) {
            value = number.formatted(.number.grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
        } else {
            value = nil
        }
    }
}

/// The v3 product reply: `code`, `status`, `result`, `errors`, `warnings`
/// and `product`. Unknown keys are ignored.
struct OFFResponse: Decodable, Sendable {
    var status: String?
    var result: OFFResult?
    var errors: [OFFMessage]?
    var product: OFFProduct?

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        status = try? container.decodeIfPresent(String.self, forKey: .status)
        result = try? container.decodeIfPresent(OFFResult.self, forKey: .result)
        errors = try? container.decodeIfPresent([OFFMessage].self, forKey: .errors)
        product = try? container.decodeIfPresent(OFFProduct.self, forKey: .product)
    }

    private enum CodingKeys: String, CodingKey {
        case status, result, errors, product
    }

    /// Every id that says what went wrong: `result.id` and each error's id.
    var problemIDs: [String] {
        [result?.id].compactMap { $0 } + (errors ?? []).compactMap(\.resolvedID)
    }
}

/// A v1 search reply. Only `products` is read.
struct OFFSearchResponse: Decodable, Sendable {
    var products: [OFFProduct]
}

struct OFFResult: Decodable, Sendable {
    var id: String?
}

/// An entry in `errors`. A real not-found reply carries its id in
/// `message.id`; a top-level `id` is the fallback.
struct OFFMessage: Decodable, Sendable {
    struct Message: Decodable, Sendable {
        var id: String?
    }

    var message: Message?
    var id: String?

    var resolvedID: String? { message?.id ?? id }
}

/// The product fields Trim asks for.
struct OFFProduct: Decodable, Hashable, Sendable {
    var code: String?
    var productName: String?
    var brands: String?
    /// Label values. `nutriments_estimated` is never read.
    var nutriments: [String: FlexibleDouble]
    var servingSize: String?
    var servingQuantity: Double?
    var quantity: String?
    var productQuantityUnit: String?
    var servingQuantityUnit: String?

    init(
        code: String? = nil, productName: String? = nil, brands: String? = nil,
        nutriments: [String: Double] = [:], servingSize: String? = nil, servingQuantity: Double? = nil,
        quantity: String? = nil, productQuantityUnit: String? = nil, servingQuantityUnit: String? = nil
    ) {
        self.code = code
        self.productName = productName
        self.brands = brands
        self.nutriments = nutriments.mapValues { FlexibleDouble($0) }
        self.servingSize = servingSize
        self.servingQuantity = servingQuantity
        self.quantity = quantity
        self.productQuantityUnit = productQuantityUnit
        self.servingQuantityUnit = servingQuantityUnit
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) -> String? {
            (try? container.decodeIfPresent(FlexibleString.self, forKey: key))?.value
        }
        code = text(.code)
        productName = text(.productName)
        brands = text(.brands)
        nutriments = (try? container.decodeIfPresent([String: FlexibleDouble].self, forKey: .nutriments)) ?? [:]
        servingSize = text(.servingSize)
        servingQuantity = (try? container.decodeIfPresent(FlexibleDouble.self, forKey: .servingQuantity))?.value
        quantity = text(.quantity)
        productQuantityUnit = text(.productQuantityUnit)
        servingQuantityUnit = text(.servingQuantityUnit)
    }

    private enum CodingKeys: String, CodingKey {
        case code, brands, nutriments, quantity
        case productName = "product_name"
        case servingSize = "serving_size"
        case servingQuantity = "serving_quantity"
        case productQuantityUnit = "product_quantity_unit"
        case servingQuantityUnit = "serving_quantity_unit"
    }

    /// A nutriment value, or nil when missing or not a number.
    func nutriment(_ key: String) -> Double? {
        nutriments[key]?.value
    }
}
