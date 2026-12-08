import Foundation
import OSLog

/// Why a `WorkLocation` was rejected.
nonisolated enum WorkLocationError: Error, Equatable {
    case blankName
    case invalidGeometry(GeofenceTargetError)
}

/// A worksite the user registered for attendance tracking. This is the domain-facing model (it
/// carries a display name and address), as opposed to the purely geometric `GeofenceTarget` the
/// proximity engine consumes.
///
/// Validation runs in the throwing `init` and again on decode, so a corrupt or tampered store can
/// never yield an invalid worksite (parity G9).
nonisolated struct WorkLocation: Sendable, Equatable, Codable, Identifiable {
    /// Stable identifier, reused as the region identifier.
    let id: String
    /// Human-readable label, for example "Downtown Office".
    let name: String
    /// Optional address line for display. Not used for geofencing.
    let address: String?
    let latitude: Double
    let longitude: Double
    let radiusMeters: Double

    init(
        id: String,
        name: String,
        address: String? = nil,
        latitude: Double,
        longitude: Double,
        radiusMeters: Double
    ) throws {
        do {
            try GeofenceTarget.validate(id: id, latitude: latitude, longitude: longitude, radiusMeters: radiusMeters)
        } catch let error as GeofenceTargetError {
            throw WorkLocationError.invalidGeometry(error)
        }
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw WorkLocationError.blankName
        }
        self.id = id
        self.name = name
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.radiusMeters = radiusMeters
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, address, latitude, longitude, radiusMeters
    }

    /// Decoding goes through the validating `init`.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: container.decode(String.self, forKey: .id),
            name: container.decode(String.self, forKey: .name),
            address: container.decodeIfPresent(String.self, forKey: .address),
            latitude: container.decode(Double.self, forKey: .latitude),
            longitude: container.decode(Double.self, forKey: .longitude),
            radiusMeters: container.decode(Double.self, forKey: .radiusMeters)
        )
    }

    /// Projects this worksite down to the geometric target the proximity engine uses, or `nil` if the
    /// geometry is somehow invalid. That cannot happen for a value built through `init` (it ran the same
    /// validation), but a worksite must never crash the app: a caller skips a `nil` one.
    func geofenceTarget() -> GeofenceTarget? {
        Self.target(id: id, latitude: latitude, longitude: longitude, radiusMeters: radiusMeters)
    }

    /// The projection itself, separate so the failure path is testable.
    static func target(id: String, latitude: Double, longitude: Double, radiusMeters: Double) -> GeofenceTarget? {
        do {
            return try GeofenceTarget(id: id, latitude: latitude, longitude: longitude, radiusMeters: radiusMeters)
        } catch {
            AppLog.logger("WorkLocation").error("worksite has invalid geometry; skipping it: \(String(describing: error), privacy: .private)")
            return nil
        }
    }
}
