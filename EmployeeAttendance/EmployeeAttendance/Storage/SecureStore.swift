import Foundation
import OSLog

/// Why a stored value could not be read.
nonisolated enum SecureStoreError: Error, Equatable {
    /// The value may exist but cannot be read right now (for example protected data is locked after
    /// a reboot, or the entry is not a readable file). Distinct from "absent": a caller must not
    /// treat this as an empty store and write over it.
    case unavailable(key: String)
}

/// Seam over encrypted-at-rest key/value persistence (ADR 0002, parity N1).
///
/// Reads are synchronous on purpose: repositories seed their state at construction, which must work
/// during a background relaunch before any `await` could run. Writes are fire-and-forget from the
/// caller's point of view; the default implementation orders them on a serial writer.
///
/// Every stored type carries its own `schemaVersion` (ADR 0002), so a future schema change has a
/// migration hook.
protocol SecureStore: AnyObject {
    /// The value stored under `key`; `nil` if there is none or its bytes cannot be decoded.
    ///
    /// - Throws: `SecureStoreError.unavailable` when the entry exists or may exist but cannot be read.
    ///   Callers degrade (empty state) and must NOT persist over the key afterwards, or real data is lost.
    func load<Value: Decodable>(_ type: Value.Type, forKey key: String) throws -> Value?

    /// Stores `value` under `key`, replacing any previous value. A failure is logged, not thrown.
    func save<Value: Encodable>(_ value: Value, forKey key: String)

    /// Removes the value under `key`, if any.
    func remove(forKey key: String)

    /// Removes every stored value. Backs "delete all data".
    func removeAll()
}

/// JSON configuration shared by every `SecureStore`, so dates round-trip the same way everywhere.
nonisolated enum SecureStoreCoding {
    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }
}

/// The default `SecureStore` (ADR 0002): one JSON file per key under a directory in Application
/// Support, written with `FileProtectionType.completeUntilFirstUserAuthentication` and excluded from
/// backup.
///
/// `completeUntilFirstUserAuthentication` rather than `.complete` because a region event can
/// relaunch the app while the device is locked, and proximity state must still be readable.
///
/// Reads are synchronous (small files, needed at construction). Writes update an in-memory cache
/// immediately, so a `load` right after a `save` sees the new value, and are then applied in order by
/// a serial `FileWriter` actor off the main actor.
final class ProtectedFileStore: SecureStore {
    /// Default location: `Application Support/EmployeeAttendance/SecureStore`.
    static var defaultDirectory: URL {
        URL.applicationSupportDirectory
            .appending(path: "EmployeeAttendance", directoryHint: .isDirectory)
            .appending(path: "SecureStore", directoryHint: .isDirectory)
    }

    /// The only options used to write a value file. Unit-tested, so the protection class cannot be
    /// weakened without a failing test (the simulator cannot report it back from disk).
    nonisolated static let writeOptions: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]

    /// The only attributes used to create the store directory.
    nonisolated static var directoryAttributes: [FileAttributeKey: Any] {
        [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
    }

    private let directory: URL
    private let encoder = SecureStoreCoding.makeEncoder()
    private let decoder = SecureStoreCoding.makeDecoder()
    private let logger = AppLog.logger("ProtectedFileStore")

    /// Last value written or read per key. `nil` data means "known to be absent". An unreadable key
    /// is never cached, so a later read can succeed once protected data becomes available.
    private var cache: [String: Data?] = [:]
    /// Set by `removeAll()`. Everything on disk is (or is about to be) gone, so an uncached key is
    /// absent and must not be read back from a file the writer has not deleted yet.
    private var didRemoveAll = false
    private let operations: AsyncStream<FileOperation>.Continuation
    private let drainTask: Task<Void, Never>

    init(directory: URL = ProtectedFileStore.defaultDirectory) {
        self.directory = directory
        let (stream, continuation) = AsyncStream<FileOperation>.makeStream()
        self.operations = continuation
        let writer = FileWriter(directory: directory)
        // The drain task captures only the writer, never `self`, so it cannot keep the store alive.
        // It ends when `deinit` finishes the stream.
        self.drainTask = Task {
            for await operation in stream {
                await writer.apply(operation)
            }
        }
    }

    deinit {
        operations.finish()
        drainTask.cancel()
    }

    func load<Value: Decodable>(_ type: Value.Type, forKey key: String) throws -> Value? {
        guard let data = try data(forKey: key) else { return nil }
        do {
            return try decoder.decode(type, from: data)
        } catch {
            logger.error("failed to decode value for key \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    func save<Value: Encodable>(_ value: Value, forKey key: String) {
        do {
            let data = try encoder.encode(value)
            cache[key] = .some(data)
            operations.yield(.write(key: key, data: data))
        } catch {
            logger.error("failed to encode value for key \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    func remove(forKey key: String) {
        cache[key] = .some(nil)
        operations.yield(.remove(key: key))
    }

    func removeAll() {
        cache.removeAll()
        didRemoveAll = true
        operations.yield(.removeAll)
    }

    /// Suspends until every write queued so far has reached disk. Tests use this; the app never needs to.
    func flush() async {
        await withCheckedContinuation { continuation in
            operations.yield(.barrier(continuation))
        }
    }

    private func data(forKey key: String) throws -> Data? {
        if let cached = cache[key] { return cached }
        if didRemoveAll { return nil }
        let url = FileWriter.fileURL(in: directory, key: key)
        do {
            let data = try Data(contentsOf: url)
            cache[key] = .some(data)
            return data
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            cache[key] = .some(nil)
            return nil
        } catch {
            logger.error("value for key \(key, privacy: .public) is unavailable: \(error.localizedDescription, privacy: .public)")
            throw SecureStoreError.unavailable(key: key)
        }
    }
}

/// A unit of work for the serial writer. Order of `yield` calls is the order of application.
private nonisolated enum FileOperation: Sendable {
    case write(key: String, data: Data)
    case remove(key: String)
    case removeAll
    case barrier(CheckedContinuation<Void, Never>)
}

/// Performs file I/O off the main actor. One instance, one queue: writes can never interleave.
private actor FileWriter {
    private let directory: URL
    private let logger = AppLog.logger("ProtectedFileStore")

    init(directory: URL) {
        self.directory = directory
    }

    nonisolated static func fileURL(in directory: URL, key: String) -> URL {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let safeKey = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
        return directory.appending(path: "\(safeKey).json", directoryHint: .notDirectory)
    }

    func apply(_ operation: FileOperation) {
        switch operation {
        case let .write(key, data):
            write(data, key: key)
        case let .remove(key):
            let url = Self.fileURL(in: directory, key: key)
            do {
                if FileManager.default.fileExists(atPath: url.path) {
                    try FileManager.default.removeItem(at: url)
                }
            } catch {
                logger.error("failed to remove \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        case .removeAll:
            do {
                if FileManager.default.fileExists(atPath: directory.path) {
                    try FileManager.default.removeItem(at: directory)
                }
            } catch {
                logger.error("failed to remove all: \(error.localizedDescription, privacy: .public)")
            }
        case let .barrier(continuation):
            continuation.resume()
        }
    }

    private func write(_ data: Data, key: String) {
        do {
            try prepareDirectory()
            var url = Self.fileURL(in: directory, key: key)
            try data.write(to: url, options: ProtectedFileStore.writeOptions)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
        } catch {
            logger.error("failed to write \(key, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    private func prepareDirectory() throws {
        var url = directory
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: ProtectedFileStore.directoryAttributes
        )
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }
}
