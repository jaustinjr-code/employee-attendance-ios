import Foundation
import OSLog

/// A `SecureStore` held in memory, used by unit tests and by the UI-test container. It still
/// round-trips through JSON so Codable and validation bugs surface the same way they would on disk.
final class InMemorySecureStore: SecureStore {
    private var storage: [String: Data] = [:]
    private var unavailableKeys: Set<String> = []
    private let encoder = SecureStoreCoding.makeEncoder()
    private let decoder = SecureStoreCoding.makeDecoder()
    private let logger = AppLog.logger("InMemorySecureStore")

    init() {}

    func load<Value: Decodable>(_ type: Value.Type, forKey key: String) throws -> Value? {
        if unavailableKeys.contains(key) { throw SecureStoreError.unavailable(key: key) }
        guard let data = storage[key] else { return nil }
        do {
            return try decoder.decode(type, from: data)
        } catch {
            logger.error("failed to decode value for key \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    func save<Value: Encodable>(_ value: Value, forKey key: String) {
        do {
            storage[key] = try encoder.encode(value)
        } catch {
            logger.error("failed to encode value for key \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    func remove(forKey key: String) {
        storage[key] = nil
    }

    func removeAll() {
        storage.removeAll()
    }

#if DEBUG
    /// Test hook: plant raw bytes under a key, for example to simulate a corrupt store.
    func setRawData(_ data: Data, forKey key: String) {
        storage[key] = data
    }

    /// Test hook: make `load` throw `unavailable` for a key, as when protected data is locked.
    func setUnavailable(_ unavailable: Bool, forKey key: String) {
        if unavailable { unavailableKeys.insert(key) } else { unavailableKeys.remove(key) }
    }

    /// Test hook: the raw bytes under a key, ignoring availability.
    func rawData(forKey key: String) -> Data? {
        storage[key]
    }
#endif
}
