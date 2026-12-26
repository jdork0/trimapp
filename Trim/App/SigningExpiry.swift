import Foundation

/// Reads when this build stops opening: the earlier of the provisioning
/// profile's expiry and the signing certificate's. After that date the app
/// won't launch until a new build is installed from Xcode.
enum SigningExpiry {
    /// What the app needs from `embedded.mobileprovision`.
    struct Profile: Equatable {
        var expiration: Date?
        /// `DeveloperCertificates`: every development certificate of the
        /// team, in DER form. One of them signed the build.
        var certificates: [Data]
    }

    /// Nil when the bundle has no `embedded.mobileprovision` (Simulator
    /// builds) or the file can't be parsed.
    static func expirationDate(bundle: Bundle = .main) -> Date? {
        guard let url = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let profile = parseProfile(data)
        else { return nil }
        let executable = bundle.executableURL.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }
        return expiry(of: profile, executable: executable)
    }

    /// The earlier of the profile's expiry and the signing certificate's.
    ///
    /// The executable's code signature holds the signing certificate's exact
    /// bytes (checked on a device build on 2026-12-08), so the certificate
    /// found in `executable` is the one that signed it. When none is found,
    /// the earliest certificate in the profile is used, so the date shown
    /// is never later than the real one.
    static func expiry(of profile: Profile, executable: Data?) -> Date? {
        let signing = executable.flatMap { executable in
            profile.certificates.first { executable.range(of: $0) != nil }
        }
        let certificateExpiry: Date? = if let signing {
            CertificateDate.notAfter(signing)
        } else {
            profile.certificates.compactMap(CertificateDate.notAfter).min()
        }
        return [profile.expiration, certificateExpiry].compactMap { $0 }.min()
    }

    /// The profile is a signed CMS blob with a plain XML plist inside. This
    /// finds the bytes from `<?xml` to `</plist>` and reads `ExpirationDate`
    /// and `DeveloperCertificates`.
    static func parseProfile(_ data: Data) -> Profile? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex)
        else { return nil }
        let plistData = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil),
              let dictionary = plist as? [String: Any]
        else { return nil }
        return Profile(
            expiration: dictionary["ExpirationDate"] as? Date,
            certificates: dictionary["DeveloperCertificates"] as? [Data] ?? [])
    }

    /// True when the build stops opening in less than 30 days.
    static func shouldWarn(expiry: Date?, now: Date) -> Bool {
        guard let expiry else { return false }
        return expiry.timeIntervalSince(now) < 30 * 24 * 60 * 60
    }
}

/// Reads a certificate's "not valid after" date from its DER bytes. iOS 17
/// has no public API for it (`SecCertificateCopyNotValidAfterDate` needs
/// iOS 18), and the layout is fixed by RFC 5280:
/// Certificate ::= SEQUENCE { tbsCertificate SEQUENCE { [0] version
/// (optional), serialNumber, signature, issuer, validity SEQUENCE
/// { notBefore, notAfter }, … }, … }.
enum CertificateDate {
    static func notAfter(_ der: Data) -> Date? {
        var outer = DERReader(der)
        guard let certificate = outer.next(), certificate.tag == 0x30 else { return nil }
        var certificateFields = DERReader(certificate.content)
        guard let tbs = certificateFields.next(), tbs.tag == 0x30 else { return nil }

        var fields = DERReader(tbs.content)
        var field = fields.next()
        if field?.tag == 0xA0 {  // [0] version
            field = fields.next()
        }
        guard field?.tag == 0x02,  // serialNumber
              fields.next()?.tag == 0x30,  // signature algorithm
              fields.next()?.tag == 0x30,  // issuer
              let validity = fields.next(), validity.tag == 0x30
        else { return nil }

        var times = DERReader(validity.content)
        guard times.next() != nil, let notAfter = times.next() else { return nil }
        return date(notAfter)
    }

    /// UTCTime (`YYMMDDHHMMSSZ`, years 1950–2049) or GeneralizedTime
    /// (`YYYYMMDDHHMMSSZ`), the only forms RFC 5280 allows.
    private static func date(_ element: DERReader.Element) -> Date? {
        guard let text = String(bytes: element.content, encoding: .ascii), text.hasSuffix("Z") else { return nil }
        let digits = text.dropLast()
        guard digits.allSatisfy(\.isNumber) else { return nil }
        let year: Int
        let rest: Substring
        switch (element.tag, digits.count) {
        case (0x17, 12):
            let short = Int(digits.prefix(2))!
            year = short < 50 ? 2000 + short : 1900 + short
            rest = digits.dropFirst(2)
        case (0x18, 14):
            year = Int(digits.prefix(4))!
            rest = digits.dropFirst(4)
        default:
            return nil
        }
        let parts = stride(from: 0, to: 10, by: 2).map { offset -> Int in
            let start = rest.index(rest.startIndex, offsetBy: offset)
            return Int(rest[start..<rest.index(start, offsetBy: 2)])!
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(
            year: year, month: parts[0], day: parts[1], hour: parts[2], minute: parts[3], second: parts[4]))
    }
}

/// Reads DER elements one after another: a one-byte tag, a length, then the
/// content. Anything malformed ends the reading.
struct DERReader {
    struct Element {
        let tag: UInt8
        let content: ArraySlice<UInt8>
    }

    private let bytes: ArraySlice<UInt8>
    private var index: Int

    init(_ data: Data) {
        self.init(ArraySlice([UInt8](data)))
    }

    init(_ bytes: ArraySlice<UInt8>) {
        self.bytes = bytes
        index = bytes.startIndex
    }

    mutating func next() -> Element? {
        guard index + 2 <= bytes.endIndex else { return nil }
        let tag = bytes[index]
        var cursor = index + 1
        var length = Int(bytes[cursor])
        cursor += 1
        if length & 0x80 != 0 {
            let count = length & 0x7F
            guard (1...4).contains(count), cursor + count <= bytes.endIndex else { return nil }
            length = bytes[cursor..<cursor + count].reduce(0) { $0 << 8 | Int($1) }
            cursor += count
        }
        guard length >= 0, cursor + length <= bytes.endIndex else { return nil }
        index = cursor + length
        return Element(tag: tag, content: bytes[cursor..<cursor + length])
    }
}
