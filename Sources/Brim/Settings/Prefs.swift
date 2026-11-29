import Foundation

/// Typed reads and writes over `UserDefaults`, used by `AppSettings`.
enum Prefs {
    static let store = UserDefaults.standard

    static func value<T>(_ key: String, _ fallback: T) -> T {
        store.object(forKey: key) as? T ?? fallback
    }

    static func choice<T: RawRepresentable>(_ key: String, _ fallback: T) -> T where T.RawValue == String {
        store.string(forKey: key).flatMap(T.init(rawValue:)) ?? fallback
    }

    /// Reads an ordered list of choices. Values added in newer versions are appended so a
    /// saved order never hides a new tab or toggle.
    static func ordered<T: RawRepresentable & CaseIterable & Equatable>(_ key: String, _ fallback: [T]) -> [T] where T.RawValue == String {
        guard let raw = store.stringArray(forKey: key) else { return fallback }
        var result = raw.compactMap(T.init(rawValue:))
        for value in T.allCases where !result.contains(value) {
            result.append(value)
        }
        return result
    }

    static func decoded<T: Decodable>(_ key: String) -> T? {
        guard let data = store.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func encode<T: Encodable>(_ value: T?, _ key: String) {
        guard let value else {
            store.removeObject(forKey: key)
            return
        }
        store.set(try? JSONEncoder().encode(value), forKey: key)
    }

    static func set(_ value: Any?, _ key: String) {
        store.set(value, forKey: key)
    }

    static func set<T: RawRepresentable>(_ values: [T], _ key: String) where T.RawValue == String {
        store.set(values.map(\.rawValue), forKey: key)
    }
}
