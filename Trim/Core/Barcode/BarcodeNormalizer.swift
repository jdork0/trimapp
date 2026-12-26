import Foundation

/// The barcode types the scanner reads. The app's own enum, so this file
/// doesn't import Vision; `ScannerView` maps from VisionKit. UPC-A codes
/// are read through `ean13`.
enum Symbology: Hashable, Sendable {
    case ean13, ean8, upce
}

enum BarcodeResult: Hashable, Sendable {
    /// A product. `key` is the 13-digit form stored in `food.barcode` and
    /// sent to Open Food Facts.
    case product(key: String)
    /// An in-store price or weight label.
    case inStore
    case invalid
}

/// Turns a scanned or typed code into one 13-digit key, so the same product
/// matches its saved food however it was read. Missing digits are never
/// filled in.
enum BarcodeNormalizer {
    static func normalize(_ raw: String, symbology: Symbology?) -> BarcodeResult {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty, code.allSatisfy({ $0.isASCII && $0.isNumber }) else { return .invalid }
        let digits = code.map { Int(String($0))! }

        switch symbology {
        case .ean13:
            switch digits.count {
            case 13: return ean13(digits)
            case 12: return upcA(digits)
            default: return .invalid
            }
        case .ean8:
            return digits.count == 8 ? ean8(digits) : .invalid
        case .upce:
            return upcE(digits)
        case nil:
            return typed(digits)
        }
    }

    // MARK: Typed codes, read by length

    private static func typed(_ digits: [Int]) -> BarcodeResult {
        switch digits.count {
        case 13:
            return ean13(digits)
        case 12:
            return upcA(digits)
        case 8:
            // A UPC-E label prints all 8 digits, so a typed UPC-E gets the
            // same key as the camera read.
            if digits[0] <= 1, case .product = upcE(digits) {
                return upcE(digits)
            }
            return ean8(digits)
        case 6, 7:
            return upcE(digits)
        default:
            return .invalid
        }
    }

    // MARK: Symbologies

    private static func ean13(_ digits: [Int]) -> BarcodeResult {
        guard hasValidCheckDigit(digits) else { return .invalid }
        return product(key: digits)
    }

    private static func upcA(_ digits: [Int]) -> BarcodeResult {
        guard hasValidCheckDigit(digits) else { return .invalid }
        return product(key: [0] + digits)
    }

    private static func ean8(_ digits: [Int]) -> BarcodeResult {
        guard hasValidCheckDigit(digits) else { return .invalid }
        if digits[0] == 0 || digits[0] == 2 {
            return .inStore
        }
        return product(key: Array(repeating: 0, count: 5) + digits)
    }

    /// 6 digits: the body, number system 0. 7: number system and body, check
    /// digit computed. 8: number system, body and check digit, verified.
    private static func upcE(_ digits: [Int]) -> BarcodeResult {
        let numberSystem: Int
        let body: [Int]
        switch digits.count {
        case 6:
            numberSystem = 0
            body = digits
        case 7, 8:
            numberSystem = digits[0]
            body = Array(digits[1...6])
        default:
            return .invalid
        }
        guard numberSystem <= 1 else { return .invalid }

        let upcA11 = [numberSystem] + expand(body)
        let check = checkDigit(for: upcA11)
        if digits.count == 8, digits[7] != check {
            return .invalid
        }
        return product(key: [0] + upcA11 + [check])
    }

    /// The UPC-E body as the 10 middle digits of a UPC-A code.
    private static func expand(_ d: [Int]) -> [Int] {
        switch d[5] {
        case 0, 1, 2: [d[0], d[1], d[5], 0, 0, 0, 0, d[2], d[3], d[4]]
        case 3: [d[0], d[1], d[2], 0, 0, 0, 0, 0, d[3], d[4]]
        case 4: [d[0], d[1], d[2], d[3], 0, 0, 0, 0, 0, d[4]]
        default: [d[0], d[1], d[2], d[3], d[4], 0, 0, 0, 0, d[5]]
        }
    }

    // MARK: Helpers

    /// A 13-digit key, or `.inStore` for UPC-A number system 2 (`02…`) and
    /// EAN prefixes 20–29 (`2…`).
    private static func product(key digits: [Int]) -> BarcodeResult {
        let key = digits.map(String.init).joined()
        if key.hasPrefix("02") || key.hasPrefix("2") {
            return .inStore
        }
        return .product(key: key)
    }

    private static func hasValidCheckDigit(_ digits: [Int]) -> Bool {
        checkDigit(for: Array(digits.dropLast())) == digits.last
    }

    /// The GS1 mod-10 check digit: weights 3, 1, 3, … from the rightmost
    /// data digit.
    static func checkDigit(for data: [Int]) -> Int {
        let sum = data.reversed().enumerated().reduce(0) { total, pair in
            total + pair.element * (pair.offset.isMultiple(of: 2) ? 3 : 1)
        }
        return (10 - sum % 10) % 10
    }
}
