import Foundation
import Testing
@testable import EmployeeAttendance

struct DistanceFormatterTests {
    private let us = Locale(identifier: "en_US")

    private func normalized(_ string: String) -> String {
        string.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
    }

    @Test func metricRendersMetersBelowAKilometer() {
        #expect(normalized(DistanceFormatter.format(meters: 150, system: .metric, locale: us)) == "150 m")
    }

    @Test func metricRollsUpToKilometers() {
        #expect(normalized(DistanceFormatter.format(meters: 1_500, system: .metric, locale: us)) == "1.5 km")
    }

    @Test func imperialRendersFeetBelowAMile() {
        #expect(normalized(DistanceFormatter.format(meters: 50, system: .imperial, locale: us)) == "164 ft")
    }

    @Test func imperialRollsUpToMiles() {
        #expect(normalized(DistanceFormatter.format(meters: 2_000, system: .imperial, locale: us)) == "1.2 mi")
    }

    @Test func radiusPresetsRenderInBothSystems() {
        let metric = RadiusOption.allCases.map { normalized(DistanceFormatter.format(meters: $0.meters, system: .metric, locale: us)) }
        let imperial = RadiusOption.allCases.map { normalized(DistanceFormatter.format(meters: $0.meters, system: .imperial, locale: us)) }
        #expect(metric == ["50 m", "150 m", "600 m"])
        #expect(imperial == ["164 ft", "492 ft", "1,969 ft"])
    }

    @Test func systemDefaultIsImperialForUSAndMetricElsewhere() {
        #expect(MeasurementSystem.systemDefault(locale: us) == .imperial)
        #expect(MeasurementSystem.systemDefault(locale: Locale(identifier: "fr_FR")) == .metric)
        #expect(MeasurementSystem.systemDefault(locale: Locale(identifier: "en_GB")) == .metric)
        #expect(MeasurementSystem.systemDefault(locale: Locale(identifier: "my_MM")) == .imperial)
    }
}
