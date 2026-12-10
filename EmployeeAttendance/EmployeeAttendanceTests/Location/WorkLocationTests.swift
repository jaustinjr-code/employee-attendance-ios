import Foundation
import Testing
@testable import EmployeeAttendance

struct WorkLocationTests {
    private func make(
        id: String = "office", name: String = "Office", latitude: Double = 37, longitude: Double = -122,
        radius: Double = 100
    ) throws -> WorkLocation {
        try WorkLocation(id: id, name: name, latitude: latitude, longitude: longitude, radiusMeters: radius)
    }

    @Test func validLocationProjectsToMatchingTarget() throws {
        let location = try make()
        let target = try #require(location.geofenceTarget())
        #expect(target.id == location.id)
        #expect(target.latitude == location.latitude)
        #expect(target.longitude == location.longitude)
        #expect(target.radiusMeters == location.radiusMeters)
    }

    @Test func aProjectionThatCannotBeBuiltIsNilInsteadOfCrashing() {
        #expect(WorkLocation.target(id: "a", latitude: 999, longitude: 0, radiusMeters: 100) == nil)
        #expect(WorkLocation.target(id: " ", latitude: 0, longitude: 0, radiusMeters: 100) == nil)
        #expect(WorkLocation.target(id: "a", latitude: 0, longitude: 0, radiusMeters: -1) == nil)
        #expect(WorkLocation.target(id: "a", latitude: 1, longitude: 2, radiusMeters: 100)?.id == "a")
    }

    @Test func blankIdRejected() {
        #expect(throws: WorkLocationError.invalidGeometry(.blankId)) { try make(id: " ") }
    }

    @Test func blankNameRejected() {
        #expect(throws: WorkLocationError.blankName) { try make(name: "") }
    }

    @Test func latitudeOutOfRangeRejected() {
        #expect(throws: WorkLocationError.invalidGeometry(.latitudeOutOfRange(91))) { try make(latitude: 91) }
    }

    @Test func longitudeOutOfRangeRejected() {
        #expect(throws: WorkLocationError.invalidGeometry(.longitudeOutOfRange(-181))) { try make(longitude: -181) }
    }

    @Test(arguments: [0.0, -5.0, .infinity, .nan, 1_000_000.0])
    func invalidRadiusRejected(radius: Double) {
        #expect(throws: WorkLocationError.self) { try make(radius: radius) }
    }

    @Test func codableRoundTrips() throws {
        let location = try WorkLocation(
            id: "a", name: "A", address: "1 Main St", latitude: 1, longitude: 2, radiusMeters: 150
        )
        let data = try JSONEncoder().encode(location)
        #expect(try JSONDecoder().decode(WorkLocation.self, from: data) == location)
    }

    @Test func decodingRunsValidation() {
        let json = #"{"id":"a","name":"A","latitude":95,"longitude":2,"radiusMeters":150}"#
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(WorkLocation.self, from: Data(json.utf8))
        }
    }

    @Test func radiusOptionPresets() {
        #expect(RadiusOption.near.meters == 50)
        #expect(RadiusOption.default.meters == 150)
        #expect(RadiusOption.distant.meters == 600)
        #expect(RadiusOption.allCases.count == 3)
    }
}
