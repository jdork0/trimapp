import XCTest
@testable import Trim

final class SigningExpiryTests: XCTestCase {
    func testParseFindsExpirationDateInsideJunk() throws {
        let plist = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0">
            <dict>
                <key>AppIDName</key>
                <string>Trim</string>
                <key>ExpirationDate</key>
                <date>2027-12-06T18:30:00Z</date>
            </dict>
            </plist>
            """
        var data = Data([0x30, 0x82, 0x4E, 0x1F, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x07, 0x02])
        data.append(Data(plist.utf8))
        data.append(Data([0xA0, 0x82, 0x0D, 0x00, 0x00, 0xFF]))

        let expected = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-12-06T18:30:00Z"))
        XCTAssertEqual(SigningExpiry.parseProfile(data), SigningExpiry.Profile(expiration: expected, certificates: []))
    }

    func testParseWithoutPlistReturnsNil() {
        XCTAssertNil(SigningExpiry.parseProfile(Data([0x30, 0x82, 0x00, 0x01, 0x02])))
        XCTAssertNil(SigningExpiry.parseProfile(Data("<?xml version=\"1.0\"?> no end".utf8)))
    }

    // MARK: Certificates

    /// Self-signed test certificates made with LibreSSL for these tests.
    /// `short`: v1, both dates as UTCTime, not after 2028-01-12 14:39:23 UTC.
    /// `long`: v3, not after as GeneralizedTime, 2054-04-25 14:39:29 UTC.
    private let short = Data(base64Encoded: "MIIBKzCB0gIJAPobaReVm/SVMAoGCCqGSM49BAMCMB4xHDAaBgNVBAMME0NhbFRyYWNrIFRlc3QgU2hvcnQwHhcNMjYxMjA4MTQzOTIzWhcNMjgwMTEyMTQzOTIzWjAeMRwwGgYDVQQDDBNDYWxUcmFjayBUZXN0IFNob3J0MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE7A/RYp0AbpBVGN2YoQ5WZbt4cHwmy5J3N5x2i7Gyp/aK6jstU/t6mlAnPjBbnr+nNVv+axMXwnxhcVScDDVHWTAKBggqhkjOPQQDAgNIADBFAiAPK996lQojRSEkF0isAHR5kpasPivlCrY6pHR3fqqJ7QIhAIXKp2yhZFCio9BZEC/ba2Ut/Ty253ytnJEGhva4rfBE")!
    private let long = Data(base64Encoded: "MIIBQDCB5qADAgECAgkAorHKtSnZfYowCgYIKoZIzj0EAwIwHTEbMBkGA1UEAwwSQ2FsVHJhY2sgVGVzdCBMb25nMCAXDTI2MTIwODE0MzkyOVoYDzIwNTQwNDI1MTQzOTI5WjAdMRswGQYDVQQDDBJDYWxUcmFjayBUZXN0IExvbmcwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNCAATsD9FinQBukFUY3ZihDlZlu3hwfCbLknc3nHaLsbKn9orqOy1T+3qaUCc+MFuev6c1W/5rExfCfGFxVJwMNUdZow0wCzAJBgNVHRMEAjAAMAoGCCqGSM49BAMCA0kAMEYCIQCYZWhGli064O3pIEdNrOkd7mPfOOtUrEQm+Z1rLmUg7QIhAKLJq7Be5TbiJvJMOnAYFMlAbDxqIiG7i1E3sJUUp1aL")!

    private func utc(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    func testCertificateNotAfterInBothTimeForms() {
        XCTAssertEqual(CertificateDate.notAfter(short), utc("2028-01-12T14:39:23Z"))
        XCTAssertEqual(CertificateDate.notAfter(long), utc("2054-04-25T14:39:29Z"))
    }

    func testMalformedCertificateGivesNil() {
        XCTAssertNil(CertificateDate.notAfter(Data()))
        XCTAssertNil(CertificateDate.notAfter(short.prefix(60)))
        XCTAssertNil(CertificateDate.notAfter(Data([0x30, 0x84, 0xFF, 0xFF, 0xFF, 0xFF])))
    }

    func testProfileCertificatesAreRead() throws {
        let plist = try PropertyListSerialization.data(
            fromPropertyList: ["ExpirationDate": utc("2027-12-08T14:04:13Z"), "DeveloperCertificates": [short, long]],
            format: .xml, options: 0)
        var data = Data([0x30, 0x80])
        data.append(plist)
        let profile = try XCTUnwrap(SigningExpiry.parseProfile(data))
        XCTAssertEqual(profile.certificates, [short, long])
        XCTAssertEqual(profile.expiration, utc("2027-12-08T14:04:13Z"))
    }

    /// The certificate whose bytes are in the executable's signature is the
    /// one that signed the build.
    func testExpiryIsTheEarlierOfProfileAndSigningCertificate() {
        let profile = SigningExpiry.Profile(expiration: utc("2029-06-01T00:00:00Z"), certificates: [long, short])
        func executable(containing certificate: Data) -> Data {
            Data(repeating: 0xCF, count: 500) + certificate + Data(repeating: 0, count: 100)
        }
        // Signed with the short one: its date comes before the profile's.
        XCTAssertEqual(
            SigningExpiry.expiry(of: profile, executable: executable(containing: short)), utc("2028-01-12T14:39:23Z"))
        // Signed with the long one: the profile's date comes first.
        XCTAssertEqual(
            SigningExpiry.expiry(of: profile, executable: executable(containing: long)), utc("2029-06-01T00:00:00Z"))
    }

    func testUnknownSignerUsesTheEarliestCertificate() {
        let profile = SigningExpiry.Profile(expiration: utc("2029-06-01T00:00:00Z"), certificates: [long, short])
        XCTAssertEqual(SigningExpiry.expiry(of: profile, executable: Data([1, 2, 3])), utc("2028-01-12T14:39:23Z"))
        XCTAssertEqual(SigningExpiry.expiry(of: profile, executable: nil), utc("2028-01-12T14:39:23Z"))
    }

    func testProfileWithoutCertificatesUsesItsOwnDate() {
        let profile = SigningExpiry.Profile(expiration: utc("2027-12-08T14:04:13Z"), certificates: [])
        XCTAssertEqual(SigningExpiry.expiry(of: profile, executable: nil), utc("2027-12-08T14:04:13Z"))
    }

    func testMissingProfileReturnsNil() {
        // Test bundles have no embedded.mobileprovision.
        XCTAssertNil(SigningExpiry.expirationDate(bundle: Bundle(for: Self.self)))
    }

    func testBannerRule() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 24 * 60 * 60
        XCTAssertTrue(SigningExpiry.shouldWarn(expiry: now.addingTimeInterval(29 * day), now: now))
        XCTAssertFalse(SigningExpiry.shouldWarn(expiry: now.addingTimeInterval(31 * day), now: now))
        XCTAssertTrue(SigningExpiry.shouldWarn(expiry: now.addingTimeInterval(-day), now: now))
        XCTAssertFalse(SigningExpiry.shouldWarn(expiry: nil, now: now))
    }
}
