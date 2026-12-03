import Foundation

/// Yields to other main-actor work until `condition` holds, so tests wait on state, never on time.
/// Returns whether the condition was met within the bound.
@MainActor
@discardableResult
func settle(_ condition: @MainActor () -> Bool = { true }, attempts: Int = 2_000) async -> Bool {
    for _ in 0..<attempts {
        if condition() { return true }
        await Task.yield()
    }
    return condition()
}

/// Lets already-queued main-actor work run, for asserting that something did NOT happen. Bounded by
/// yield count, never by time.
@MainActor
func quiesce(yields: Int = 200) async {
    for _ in 0..<yields { await Task.yield() }
}
