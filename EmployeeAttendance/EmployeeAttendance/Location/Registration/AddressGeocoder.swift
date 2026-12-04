import CoreLocation
import Foundation
import MapKit
import OSLog

/// A geographic point resolved from an address, a suggestion, or a search.
nonisolated struct GeocodedPoint: Sendable, Equatable {
    let latitude: Double
    let longitude: Double
    /// A normalized, human-readable address for display, when the platform supplies one. Not used for
    /// geofencing.
    let formattedAddress: String?
}

/// Why an address lookup produced no point. Shared by `AddressGeocoder` and `AddressAutocomplete`.
nonisolated enum AddressLookupError: Error, Equatable {
    /// The service answered and found nothing (also: a blank query, or a suggestion that is no longer
    /// current). The caller can ask the user to refine the address or capture the current location.
    case noResult
    /// The lookup could not complete: offline, throttled, or a service failure. Retrying later may work.
    case network
    /// The calling task was cancelled, or the request was cancelled. Never show this to the user.
    case cancelled
}

/// Seam over forward and reverse geocoding (parity W5). The "enter an address" capture mode and the
/// "add an address to a captured location" step both go through here, so the registration view model
/// is unit-testable without the network.
///
/// ### Contract (for fakes)
/// - Both methods are main-actor isolated, async, and may suspend for a network round trip. Neither
///   mutates shared state, so a caller can run them concurrently.
/// - They throw only `AddressLookupError`, never return nil. `noResult` is the "nothing found" answer.
/// - A blank or whitespace-only query throws `noResult` without touching the network.
/// - Cancelling the calling task makes a pending call throw `cancelled`.
/// - Whether reverse geocoding is *allowed* is NOT decided here. The caller reads
///   `PrivacySettingsStore.reverseGeocodeEnabled` and skips the call when it is false (parity W6).
protocol AddressGeocoder: AnyObject {
    /// The best match for `query`.
    /// - Throws: `AddressLookupError`.
    func geocode(_ query: String) async throws(AddressLookupError) -> GeocodedPoint

    /// The nearest address for a captured coordinate, as one display line.
    /// - Throws: `AddressLookupError`.
    func reverseGeocode(latitude: Double, longitude: Double) async throws(AddressLookupError) -> String
}

/// Pure helpers for `PlatformAddressGeocoder`, kept apart so they are unit-testable without the network.
nonisolated enum AddressLookupFormatting {
    /// Joins the non-blank parts with ", " (street line, locality, region), or `nil` if all are blank.
    static func line(_ parts: [String?]) -> String? {
        let kept = parts.compactMap { part -> String? in
            guard let trimmed = part?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
            return trimmed
        }
        return kept.isEmpty ? nil : kept.joined(separator: ", ")
    }

    /// The street line of a placemark: house number then street, for example "1 Infinite Loop".
    static func streetLine(subThoroughfare: String?, thoroughfare: String?) -> String? {
        let parts = [subThoroughfare, thoroughfare].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// Maps any error from CoreLocation or MapKit geocoding or search onto `AddressLookupError`.
    static func map(_ error: any Error) -> AddressLookupError {
        if error is CancellationError { return .cancelled }
        if let lookup = error as? AddressLookupError { return lookup }
        if let urlError = error as? URLError, urlError.code == .cancelled { return .cancelled }
        if let clError = error as? CLError {
            switch clError.code {
            case .geocodeCanceled: return .cancelled
            case .geocodeFoundNoResult, .geocodeFoundPartialResult: return .noResult
            default: return .network
            }
        }
        if let mkError = error as? MKError {
            switch mkError.code {
            case .placemarkNotFound: return .noResult
            default: return .network
            }
        }
        return .network
    }
}

/// Runs one callback-based lookup as an async call that cancels the request when the calling task is
/// cancelled. Shared by `PlatformAddressGeocoder` and `MapKitAddressAutocomplete.resolve`.
///
/// The platform request objects are not `Sendable`, so they never leave the main actor: `start` builds
/// and starts the request on the main actor and returns its cancel action. `run` guarantees the result is
/// delivered exactly once, even if the platform never calls back after a cancel.
@MainActor
enum CancellableLookup {
    /// - Parameter start: starts the request, arranges for `finish` to be called with its result, and
    ///   returns the action that cancels it.
    static func run<T: Sendable>(
        _ start: @MainActor (_ finish: @escaping @MainActor (Result<T, AddressLookupError>) -> Void) -> @MainActor () -> Void
    ) async throws(AddressLookupError) -> T {
        let call = Call<T>()
        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Result<T, AddressLookupError>, Never>) in
                call.begin(continuation, start: start)
            }
        } onCancel: {
            // A one-shot hop to the main actor that ends as soon as it has cancelled the request, so it
            // is not a long-lived task and needs no owner.
            Task { @MainActor in call.cancel() }
        }
        return try result.get()
    }

    /// One lookup's state. Main-actor isolated, so `cancel` racing `finish` cannot interleave.
    private final class Call<T: Sendable> {
        private var continuation: CheckedContinuation<Result<T, AddressLookupError>, Never>?
        private var cancelRequest: (@MainActor () -> Void)?
        private var isCancelled = false
        private var isFinished = false

        func begin(
            _ continuation: CheckedContinuation<Result<T, AddressLookupError>, Never>,
            start: @MainActor (@escaping @MainActor (Result<T, AddressLookupError>) -> Void) -> @MainActor () -> Void
        ) {
            self.continuation = continuation
            if isCancelled { // Cancelled before the request existed: resume now, never start it.
                finish(.failure(.cancelled))
                return
            }
            cancelRequest = start { [self] result in finish(result) }
        }

        func cancel() {
            guard !isFinished else { return }
            isCancelled = true
            // Not begun yet: `begin` sees the flag and resumes. Finishing here would find no continuation
            // to resume and would latch `isFinished`, leaving `begin` to hang.
            guard continuation != nil else { return }
            cancelRequest?()
            finish(.failure(.cancelled))
        }

        private func finish(_ result: Result<T, AddressLookupError>) {
            guard !isFinished else { return }
            isFinished = true
            cancelRequest = nil
            continuation?.resume(returning: result)
            continuation = nil
        }
    }
}

/// `AddressGeocoder` over MapKit's geocoding requests on iOS 26 and later, and `CLGeocoder` before that
/// (`CLGeocoder` is deprecated in the iOS 26 SDK, so it appears only in the fallback branch).
///
/// Each call builds its own request, so there is no shared mutable state. Addresses and coordinates are
/// logged `privacy: .private`.
final class PlatformAddressGeocoder: AddressGeocoder {
    private let locale: Locale
    private let logger = AppLog.logger("AddressGeocoder")

    init(locale: Locale = .current) {
        self.locale = locale
    }

    func geocode(_ query: String) async throws(AddressLookupError) -> GeocodedPoint {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .noResult }
        logger.debug("geocode: \(trimmed, privacy: .private)")
        do {
            let point = try await lookUp(address: trimmed)
            logger.debug("geocode: found \(point.latitude, privacy: .private),\(point.longitude, privacy: .private)")
            return point
        } catch {
            let mapped = AddressLookupFormatting.map(error)
            logger.warning("geocode failed: \(String(describing: mapped), privacy: .public)")
            throw mapped
        }
    }

    func reverseGeocode(latitude: Double, longitude: Double) async throws(AddressLookupError) -> String {
        logger.debug("reverse geocode: \(latitude, privacy: .private),\(longitude, privacy: .private)")
        do {
            let line = try await lookUp(location: CLLocation(latitude: latitude, longitude: longitude))
            logger.debug("reverse geocode: \(line, privacy: .private)")
            return line
        } catch {
            let mapped = AddressLookupFormatting.map(error)
            logger.warning("reverse geocode failed: \(String(describing: mapped), privacy: .public)")
            throw mapped
        }
    }

    private func lookUp(address: String) async throws(AddressLookupError) -> GeocodedPoint {
        if #available(iOS 26, *) {
            guard let request = MKGeocodingRequest(addressString: address) else { throw .noResult }
            request.preferredLocale = locale
            return try await CancellableLookup.run { finish in
                request.getMapItems { items, error in
                    if let error { return finish(.failure(AddressLookupFormatting.map(error))) }
                    guard let item = items?.first else { return finish(.failure(.noResult)) }
                    finish(.success(GeocodedPoint(
                        latitude: item.location.coordinate.latitude,
                        longitude: item.location.coordinate.longitude,
                        formattedAddress: item.address?.fullAddress
                    )))
                }
                return { request.cancel() }
            }
        } else {
            let geocoder = CLGeocoder()
            return try await CancellableLookup.run { finish in
                // `CLGeocoder` documents that its handler runs on the main thread, which is what
                // `assumeIsolated` checks.
                geocoder.geocodeAddressString(address) { placemarks, error in
                    MainActor.assumeIsolated {
                        if let error { return finish(.failure(AddressLookupFormatting.map(error))) }
                        guard let placemark = placemarks?.first, let coordinate = placemark.location?.coordinate else {
                            return finish(.failure(.noResult))
                        }
                        finish(.success(GeocodedPoint(
                            latitude: coordinate.latitude,
                            longitude: coordinate.longitude,
                            formattedAddress: Self.line(from: placemark)
                        )))
                    }
                }
                return { geocoder.cancelGeocode() }
            }
        }
    }

    private func lookUp(location: CLLocation) async throws(AddressLookupError) -> String {
        if #available(iOS 26, *) {
            guard let request = MKReverseGeocodingRequest(location: location) else { throw .noResult }
            request.preferredLocale = locale
            return try await CancellableLookup.run { finish in
                request.getMapItems { items, error in
                    if let error { return finish(.failure(AddressLookupFormatting.map(error))) }
                    guard let line = items?.first?.address?.fullAddress, !line.isEmpty else {
                        return finish(.failure(.noResult))
                    }
                    finish(.success(line))
                }
                return { request.cancel() }
            }
        } else {
            let geocoder = CLGeocoder()
            let locale = locale
            return try await CancellableLookup.run { finish in
                geocoder.reverseGeocodeLocation(location, preferredLocale: locale) { placemarks, error in
                    MainActor.assumeIsolated { // Main thread, as above.
                        if let error { return finish(.failure(AddressLookupFormatting.map(error))) }
                        guard let placemark = placemarks?.first, let line = Self.line(from: placemark) else {
                            return finish(.failure(.noResult))
                        }
                        finish(.success(line))
                    }
                }
                return { geocoder.cancelGeocode() }
            }
        }
    }

    private static func line(from placemark: CLPlacemark) -> String? {
        AddressLookupFormatting.line([
            AddressLookupFormatting.streetLine(subThoroughfare: placemark.subThoroughfare, thoroughfare: placemark.thoroughfare)
                ?? placemark.name,
            placemark.locality,
            placemark.administrativeArea,
        ])
    }
}
