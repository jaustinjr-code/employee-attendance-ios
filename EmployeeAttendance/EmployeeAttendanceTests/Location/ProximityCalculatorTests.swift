import CoreLocation
import Testing
@testable import EmployeeAttendance

struct ProximityCalculatorTests {
    private let radius = 100.0
    private let buffer = 50.0

    private func evaluate(_ current: ProximityState, distance: Double) -> ProximityState {
        ProximityCalculator.evaluate(
            current: current, distanceMeters: distance, radiusMeters: radius, exitBufferMeters: buffer
        )
    }

    @Test func insideWhenWithinRadius() {
        #expect(evaluate(.outside, distance: 80) == .inside)
    }

    @Test func exactlyAtRadiusCountsAsInside() {
        #expect(evaluate(.outside, distance: radius) == .inside)
    }

    @Test func outsideWhenBeyondRadiusPlusBuffer() {
        #expect(evaluate(.inside, distance: radius + buffer + 1) == .outside)
    }

    @Test func exactlyAtRadiusPlusBufferHoldsInside() {
        #expect(evaluate(.inside, distance: radius + buffer) == .inside)
    }

    @Test func hysteresisBandHoldsInside() {
        #expect(evaluate(.inside, distance: radius + 10) == .inside)
    }

    @Test func hysteresisBandStaysOutsideWhenPreviouslyOutside() {
        #expect(evaluate(.outside, distance: radius + 10) == .outside)
    }

    @Test func unknownResolvesToOutsideInTheBand() {
        #expect(evaluate(.unknown, distance: radius + 10) == .outside)
    }

    // Distance math is real on iOS (CLLocation.distance(from:)), so assert real distances.

    @Test func distanceToSamePointIsZero() throws {
        let target = try GeofenceTarget(id: "t", latitude: 37.7749, longitude: -122.4194, radiusMeters: 100)
        let here = CLLocationCoordinate2D(latitude: 37.7749, longitude: -122.4194)
        #expect(ProximityCalculator.distanceMeters(from: here, to: target) == 0)
    }

    @Test func oneThousandthDegreeOfLatitudeIsAbout111Meters() throws {
        let target = try GeofenceTarget(id: "t", latitude: 37.0, longitude: -122.0, radiusMeters: 100)
        let fix = CLLocationCoordinate2D(latitude: 37.001, longitude: -122.0)
        let distance = ProximityCalculator.distanceMeters(from: fix, to: target)
        #expect(abs(distance - 111.2) < 1.0)
    }

    @Test func distanceIsSymmetricAndGrowsWithSeparation() throws {
        let a = try GeofenceTarget(id: "a", latitude: 40.0, longitude: -74.0, radiusMeters: 100)
        let near = CLLocationCoordinate2D(latitude: 40.0, longitude: -74.001)
        let far = CLLocationCoordinate2D(latitude: 40.0, longitude: -74.01)
        let dNear = ProximityCalculator.distanceMeters(from: near, to: a)
        let dFar = ProximityCalculator.distanceMeters(from: far, to: a)
        #expect(dNear > 0)
        #expect(dFar > dNear * 5)
    }
}
