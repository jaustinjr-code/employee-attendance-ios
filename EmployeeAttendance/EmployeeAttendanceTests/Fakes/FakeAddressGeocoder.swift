import Foundation
@testable import EmployeeAttendance

/// An `AddressGeocoder` that answers from a script and records every request. Follows the protocol's
/// contract: blank queries throw `noResult`, and it never returns nil.
@MainActor final class FakeAddressGeocoder: AddressGeocoder {
    /// Results by trimmed query. A query not listed throws `defaultError`.
    var points: [String: GeocodedPoint] = [:]
    /// Results by "lat,lon" key from `key(latitude:longitude:)`. Not listed throws `defaultError`.
    var addresses: [String: String] = [:]
    var defaultError: AddressLookupError = .noResult
    /// When set, every call throws this instead.
    var failure: AddressLookupError?

    private(set) var geocodeQueries: [String] = []
    private(set) var reverseRequests: [(latitude: Double, longitude: Double)] = []

    static func key(latitude: Double, longitude: Double) -> String { "\(latitude),\(longitude)" }

    func geocode(_ query: String) async throws(AddressLookupError) -> GeocodedPoint {
        geocodeQueries.append(query)
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if let failure { throw failure }
        guard !trimmed.isEmpty, let point = points[trimmed] else { throw defaultError }
        return point
    }

    func reverseGeocode(latitude: Double, longitude: Double) async throws(AddressLookupError) -> String {
        reverseRequests.append((latitude, longitude))
        if let failure { throw failure }
        guard let line = addresses[Self.key(latitude: latitude, longitude: longitude)] else { throw defaultError }
        return line
    }
}
