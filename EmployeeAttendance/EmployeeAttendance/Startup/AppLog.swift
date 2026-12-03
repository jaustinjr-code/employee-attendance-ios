import OSLog

/// One place that names the logging subsystem, so every `Logger` in the app lands in the same stream.
/// Log coordinates, addresses, and worksite names with `privacy: .private` (coding-guidelines, privacy).
nonisolated enum AppLog {
    static let subsystem = "jaustinjr.EmployeeAttendance"

    static func logger(_ category: String) -> Logger {
        Logger(subsystem: subsystem, category: category)
    }
}
