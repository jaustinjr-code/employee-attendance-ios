import Testing
@testable import EmployeeAttendance

struct GeofenceTargetTests {
    private func make(
        id: String = "t1", latitude: Double = 37, longitude: Double = -122, radius: Double = 100
    ) throws -> GeofenceTarget {
        try GeofenceTarget(id: id, latitude: latitude, longitude: longitude, radiusMeters: radius)
    }

    @Test func validTargetConstructs() throws {
        let target = try make()
        #expect(target.id == "t1")
        #expect(target.radiusMeters == 100)
    }

    @Test func blankIdRejected() {
        #expect(throws: GeofenceTargetError.blankId) { try make(id: "  ") }
    }

    @Test func latitudeOutOfRangeRejected() {
        #expect(throws: GeofenceTargetError.latitudeOutOfRange(90.1)) { try make(latitude: 90.1) }
    }

    @Test func longitudeOutOfRangeRejected() {
        #expect(throws: GeofenceTargetError.longitudeOutOfRange(180.1)) { try make(longitude: 180.1) }
    }

    @Test func nanCoordinatesRejected() {
        #expect(throws: GeofenceTargetError.self) { try make(latitude: .nan) }
        #expect(throws: GeofenceTargetError.self) { try make(longitude: .nan) }
    }

    @Test(arguments: [0.0, -1.0, .infinity, .nan, GeofenceTarget.maxRadiusMeters + 1])
    func invalidRadiusRejected(radius: Double) {
        #expect(throws: GeofenceTargetError.self) { try make(radius: radius) }
    }

    @Test func radiusAtMaxAccepted() throws {
        let target = try make(radius: GeofenceTarget.maxRadiusMeters)
        #expect(target.radiusMeters == GeofenceTarget.maxRadiusMeters)
    }

    @Test func boundaryCoordinatesAccepted() throws {
        _ = try make(latitude: -90, longitude: 180)
        _ = try make(latitude: 90, longitude: -180)
    }
}
