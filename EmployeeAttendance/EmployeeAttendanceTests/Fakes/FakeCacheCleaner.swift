import Foundation
@testable import EmployeeAttendance

/// A `CacheCleaner` that only counts, so tests never delete the host app's real caches.
@MainActor final class FakeCacheCleaner: CacheCleaner {
    private(set) var clearCount = 0
    func clearAll() { clearCount += 1 }
}
