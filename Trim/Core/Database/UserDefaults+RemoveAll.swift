import Foundation

extension UserDefaults {
    /// Removes every value saved in the domain `name`: for the app's own
    /// values, its bundle identifier. One key at a time rather than with
    /// `removePersistentDomain`, so `@AppStorage` sees each change.
    func removeAllValues(inDomain name: String) {
        for key in (persistentDomain(forName: name) ?? [:]).keys {
            removeObject(forKey: key)
        }
    }
}
