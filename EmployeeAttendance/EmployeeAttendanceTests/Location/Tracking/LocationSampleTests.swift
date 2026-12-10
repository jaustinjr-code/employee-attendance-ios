import CoreLocation
import Foundation
import Testing
@testable import EmployeeAttendance

struct LocationSampleTests {
    private let time = Date(timeIntervalSince1970: 100)

    @Test(arguments: [-1.0, -0.001, Double.nan, -Double.infinity])
    func missingAccuracyIsWorstCase(accuracy: Double) {
        let sample = LocationSample(latitude: 1, longitude: 2, horizontalAccuracyMeters: accuracy, timestamp: time)
        #expect(sample.horizontalAccuracyMeters == .greatestFiniteMagnitude)
    }

    @Test(arguments: [0.0, 5.0, 1_000.0])
    func validAccuracyIsKept(accuracy: Double) {
        let sample = LocationSample(latitude: 1, longitude: 2, horizontalAccuracyMeters: accuracy, timestamp: time)
        #expect(sample.horizontalAccuracyMeters == accuracy)
    }

    @Test func buildsFromACLLocationAndMapsNegativeAccuracy() {
        let location = CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 37, longitude: -122),
            altitude: 0, horizontalAccuracy: -1, verticalAccuracy: -1, timestamp: time
        )
        let sample = LocationSample(location)
        #expect(sample.latitude == 37 && sample.longitude == -122)
        #expect(sample.horizontalAccuracyMeters == .greatestFiniteMagnitude)
        #expect(sample.timestamp == time)
        #expect(sample.coordinate.latitude == 37)
    }
}
