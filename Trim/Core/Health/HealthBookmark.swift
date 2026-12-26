import Foundation

/// The stored form of a position in Apple Health, which Apple calls an anchor:
/// the phone's ID, a colon and the anchor in base64. An anchor only means
/// something on the phone it came from, and the database can move to another
/// one in a backup.
enum HealthBookmark {
    static func encode(_ anchor: Data, device: String) -> String {
        "\(device):\(anchor.base64EncodedString())"
    }

    /// The anchor in a stored value. Nil without one, without a phone ID, or
    /// when it came from another phone.
    static func decode(_ stored: String?, device: String?) -> Data? {
        guard let device, let stored, stored.hasPrefix("\(device):") else { return nil }
        return Data(base64Encoded: String(stored.dropFirst(device.count + 1)))
    }
}
