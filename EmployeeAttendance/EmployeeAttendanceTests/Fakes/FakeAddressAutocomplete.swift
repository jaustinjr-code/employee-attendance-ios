import Combine
import Foundation
@testable import EmployeeAttendance

/// An `AddressAutocomplete` a test drives by hand: `emit(_:)` publishes suggestions as if the search
/// finished, and `resolve` answers from `points` by suggestion id.
@MainActor final class FakeAddressAutocomplete: AddressAutocomplete {
    var isEnabled = true
    var suggestions: AnyPublisher<[AddressSuggestion], Never> { subject.eraseToAnyPublisher() }
    var currentSuggestions: [AddressSuggestion] { subject.value }

    /// Points by suggestion id. A suggestion not listed throws `noResult`.
    var points: [String: GeocodedPoint] = [:]
    /// When set, `resolve` throws this instead.
    var resolveFailure: AddressLookupError?

    private(set) var queries: [(query: String, near: AddressSearchBias?)] = []
    private(set) var clearCount = 0
    private(set) var resolved: [AddressSuggestion] = []
    private let subject = CurrentValueSubject<[AddressSuggestion], Never>([])

    func updateQuery(_ query: String, near: AddressSearchBias?) {
        queries.append((query, near))
    }

    func clear() {
        clearCount += 1
        subject.send([])
    }

    func resolve(_ suggestion: AddressSuggestion) async throws(AddressLookupError) -> GeocodedPoint {
        resolved.append(suggestion)
        if let resolveFailure { throw resolveFailure }
        guard let point = points[suggestion.id] else { throw .noResult }
        return point
    }

    /// Publishes `next`, as the real search does when results arrive.
    func emit(_ next: [AddressSuggestion]) { subject.send(next) }
}
