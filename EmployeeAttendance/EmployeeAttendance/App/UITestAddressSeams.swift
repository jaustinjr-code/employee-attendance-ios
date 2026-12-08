import Combine
import Foundation

/// An `AddressGeocoder` for UI tests: nothing touches the network. Any non-blank address resolves to
/// the fixed point (37.7749, -122.4194), labelled with the query, except a query containing "nowhere",
/// which finds nothing. A reverse lookup always answers "100 Test Street".
final class UITestAddressGeocoder: AddressGeocoder {
    static let reverseAddress = "100 Test Street"

    func geocode(_ query: String) async throws(AddressLookupError) -> GeocodedPoint {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.localizedCaseInsensitiveContains("nowhere") else { throw .noResult }
        return GeocodedPoint(latitude: 37.7749, longitude: -122.4194, formattedAddress: trimmed)
    }

    func reverseGeocode(latitude: Double, longitude: Double) async throws(AddressLookupError) -> String {
        Self.reverseAddress
    }
}

/// An `AddressAutocomplete` for UI tests: nothing touches MapKit. A query of three or more characters
/// publishes one suggestion, "Test Plaza" in "100 Test Street", synchronously, and resolving it gives the
/// fixed point.
final class UITestAddressAutocomplete: AddressAutocomplete {
    let isEnabled = true
    var suggestions: AnyPublisher<[AddressSuggestion], Never> { subject.eraseToAnyPublisher() }
    var currentSuggestions: [AddressSuggestion] { subject.value }

    private let subject = CurrentValueSubject<[AddressSuggestion], Never>([])
    private static let suggestion = AddressSuggestion(id: "uitest-0", title: "Test Plaza", subtitle: "100 Test Street")

    func updateQuery(_ query: String, near: AddressSearchBias?) {
        let long = query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3
        subject.send(long ? [Self.suggestion] : [])
    }

    func clear() {
        subject.send([])
    }

    func resolve(_ suggestion: AddressSuggestion) async throws(AddressLookupError) -> GeocodedPoint {
        GeocodedPoint(latitude: 37.7749, longitude: -122.4194, formattedAddress: "Test Plaza, 100 Test Street")
    }
}

/// A `ClockNotifier` for UI tests: posts nothing and requests no authorization, so no notification
/// reaches the system.
final class UITestClockNotifier: ClockNotifier {
    func registerCategories() {}
    func post(_ request: ClockNotificationRequest) async {}
    func removeAll() async {}
}

/// A `CacheCleaner` for UI tests: removes nothing. The real one empties the app's Caches directory, which
/// on the simulator is the installed app's real one.
final class UITestCacheCleaner: CacheCleaner {
    func clearAll() {}
}
