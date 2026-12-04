import Combine
import CoreLocation
import Foundation
import MapKit
import OSLog

/// Where to favor results: a circle around the user's position (parity W7). Plain values, so a
/// view model and a fake need no MapKit.
nonisolated struct AddressSearchBias: Sendable, Equatable {
    let latitude: Double
    let longitude: Double
    /// Radius of the area to favor, in meters.
    let radiusMeters: Double

    init(latitude: Double, longitude: Double, radiusMeters: Double = AddressSearchBias.defaultRadiusMeters) {
        self.latitude = latitude
        self.longitude = longitude
        self.radiusMeters = radiusMeters
    }

    /// About a metropolitan area.
    static let defaultRadiusMeters = 25_000.0

    var region: MKCoordinateRegion {
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
            latitudinalMeters: radiusMeters * 2,
            longitudinalMeters: radiusMeters * 2
        )
    }
}

/// One address suggestion for the text the user has typed so far.
nonisolated struct AddressSuggestion: Sendable, Equatable, Identifiable {
    /// Opaque and valid only for the result set it came from. Pass the whole suggestion back to
    /// `AddressAutocomplete.resolve(_:)`; a suggestion from an older result set resolves to `noResult`.
    let id: String
    /// The primary line, for example "1 Infinite Loop" or "Apple Park".
    let title: String
    /// The secondary line, for example "Cupertino, CA, United States". May be empty.
    let subtitle: String
}

/// Seam over address autocomplete (parity W7). Real on iOS (`MKLocalSearchCompleter` needs no API key),
/// unlike the Android stub.
///
/// ### Contract (for fakes)
/// - `suggestions` replays the current value (empty at first), never fails, and publishes on the main
///   actor. It holds only the results for the most recent accepted query.
/// - `updateQuery(_:near:)` is synchronous and returns at once. A query shorter than
///   `MapKitAddressAutocomplete.minimumQueryLength` (3) characters after trimming clears the
///   suggestions instead of searching. A longer one is debounced: only the latest query in a burst is
///   searched, so a fake may publish for each call or only the last.
/// - A lookup failure publishes an empty list (and logs). It is not surfaced, because autocomplete is
///   a convenience and the user can still type a full address for `AddressGeocoder`.
/// - `clear()` cancels any pending search and publishes an empty list. Call it when the form closes.
/// - `resolve(_:)` turns a suggestion into a point, with a display address when the platform has one. It
///   throws only `AddressLookupError`. A suggestion not in the current result set throws `noResult`.
/// - `isEnabled` is false only for a stub. A caller skips the location fix that biases results when it
///   is false, as on Android.
protocol AddressAutocomplete: AnyObject {
    var isEnabled: Bool { get }

    /// The current suggestions. Replays the current value.
    var suggestions: AnyPublisher<[AddressSuggestion], Never> { get }
    var currentSuggestions: [AddressSuggestion] { get }

    /// Starts (debounced) a search for `query`, favoring results near `near`.
    func updateQuery(_ query: String, near: AddressSearchBias?)

    /// Cancels pending work and empties the suggestions.
    func clear()

    /// Resolves `suggestion` to a coordinate.
    /// - Throws: `AddressLookupError`.
    func resolve(_ suggestion: AddressSuggestion) async throws(AddressLookupError) -> GeocodedPoint
}

/// `AddressAutocomplete` over `MKLocalSearchCompleter`, with `MKLocalSearch` to resolve a suggestion.
///
/// The completer holds this object as its delegate WEAKLY, so there is no retain cycle. The debounce
/// task is the only `Task` created here: this object owns it, and `updateQuery`, `clear`, and `deinit`
/// cancel it. Everything runs on the main actor, so a result is committed with no suspension between
/// reading the generation and writing the results.
final class MapKitAddressAutocomplete: NSObject, AddressAutocomplete, MKLocalSearchCompleterDelegate {
    /// Android's rule: callers pass only queries of 3 or more characters.
    static let minimumQueryLength = 3
    static let defaultDebounce: Duration = .milliseconds(250)

    let isEnabled = true
    var suggestions: AnyPublisher<[AddressSuggestion], Never> { subject.eraseToAnyPublisher() }
    var currentSuggestions: [AddressSuggestion] { subject.value }

    private let completer = MKLocalSearchCompleter()
    private let clock: any Clock<Duration>
    private let debounce: Duration
    private let maxSuggestions: Int
    private let subject = CurrentValueSubject<[AddressSuggestion], Never>([])
    private let logger = AppLog.logger("AddressAutocomplete")
    /// The completions behind the published suggestions, by suggestion id.
    private var completions: [String: MKLocalSearchCompletion] = [:]
    private var debounceTask: Task<Void, Never>?
    /// Bumped on every accepted query and on `clear()`, so a result for a superseded query is dropped.
    private var generation = 0

    /// - Parameters:
    ///   - clock: drives the debounce. Tests pass a manual clock.
    ///   - debounce: quiet time before a query is searched.
    ///   - maxSuggestions: how many results to publish (Android: "a few").
    init(
        clock: any Clock<Duration> = ContinuousClock(),
        debounce: Duration = MapKitAddressAutocomplete.defaultDebounce,
        maxSuggestions: Int = 3
    ) {
        self.clock = clock
        self.debounce = debounce
        self.maxSuggestions = maxSuggestions
        super.init()
        completer.delegate = self // MKLocalSearchCompleter keeps this reference weak.
        // Addresses and named places resolve to one point. Pure queries ("coffee near me") do not.
        completer.resultTypes = [.address, .pointOfInterest]
    }

    deinit {
        // The completer is released with this object, and its delegate reference is weak.
        debounceTask?.cancel()
    }

    func updateQuery(_ query: String, near: AddressSearchBias?) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        debounceTask?.cancel()
        debounceTask = nil
        generation += 1
        guard trimmed.count >= Self.minimumQueryLength else {
            completer.cancel()
            publish([])
            return
        }
        let expected = generation
        let clock = clock
        let debounce = debounce
        debounceTask = Task { [weak self] in
            do { try await clock.sleep(for: debounce) } catch { return } // Superseded or cancelled.
            guard let self, expected == generation else { return }
            logger.debug("search: \(trimmed, privacy: .private)")
            if let near { completer.region = near.region }
            completer.queryFragment = trimmed
        }
    }

    func clear() {
        debounceTask?.cancel()
        debounceTask = nil
        generation += 1
        completer.cancel()
        publish([])
    }

    func resolve(_ suggestion: AddressSuggestion) async throws(AddressLookupError) -> GeocodedPoint {
        guard let completion = completions[suggestion.id] else { throw .noResult }
        let request = MKLocalSearch.Request(completion: completion)
        let title = suggestion.title
        let subtitle = suggestion.subtitle
        do {
            let point: GeocodedPoint = try await CancellableLookup.run { finish in
                let search = MKLocalSearch(request: request)
                search.start { response, error in
                    if let error { return finish(.failure(AddressLookupFormatting.map(error))) }
                    guard let item = response?.mapItems.first else { return finish(.failure(.noResult)) }
                    finish(.success(Self.point(from: item, fallbackTitle: title, fallbackSubtitle: subtitle)))
                }
                return { search.cancel() }
            }
            logger.debug("resolve: \(point.latitude, privacy: .private),\(point.longitude, privacy: .private)")
            return point
        } catch {
            logger.warning("resolve failed: \(String(describing: error), privacy: .public)")
            throw error
        }
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        // The completer delivers results for the latest fragment only, so no generation check is needed
        // here. `clear()` and a short query call `completer.cancel()` and publish empty themselves.
        var next: [AddressSuggestion] = []
        var map: [String: MKLocalSearchCompletion] = [:]
        for (index, completion) in completer.results.prefix(maxSuggestions).enumerated() {
            let id = "\(generation)-\(index)"
            next.append(AddressSuggestion(id: id, title: completion.title, subtitle: completion.subtitle))
            map[id] = completion
        }
        completions = map
        subject.send(next)
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: any Error) {
        logger.warning("autocomplete failed: \(String(describing: AddressLookupFormatting.map(error)), privacy: .public)")
        publish([])
    }

    private func publish(_ next: [AddressSuggestion]) {
        completions = [:]
        if subject.value != next { subject.send(next) }
    }

    private static func point(from item: MKMapItem, fallbackTitle: String, fallbackSubtitle: String) -> GeocodedPoint {
        let fallback = AddressLookupFormatting.line([fallbackTitle, fallbackSubtitle])
        if #available(iOS 26, *) {
            return GeocodedPoint(
                latitude: item.location.coordinate.latitude,
                longitude: item.location.coordinate.longitude,
                formattedAddress: item.address?.fullAddress ?? fallback
            )
        } else {
            // `MKMapItem.placemark` is deprecated only in the iOS 26 SDK.
            return GeocodedPoint(
                latitude: item.placemark.coordinate.latitude,
                longitude: item.placemark.coordinate.longitude,
                formattedAddress: item.placemark.title ?? fallback
            )
        }
    }
}
