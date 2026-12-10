import Foundation

/// Formats a distance in meters for a `MeasurementSystem`. Small distances read in meters or feet,
/// large ones roll up to kilometers or miles. The stored value stays in meters; only rendering changes.
nonisolated enum DistanceFormatter {
    private static let feetPerMeter = 3.28084
    private static let feetPerMile = 5280.0
    private static let metersPerKilometer = 1000.0

    static func format(
        meters: Double,
        system: MeasurementSystem? = nil,
        locale: Locale = .current
    ) -> String {
        switch system ?? .systemDefault(locale: locale) {
        case .metric:
            if meters >= metersPerKilometer {
                return string(meters / metersPerKilometer, unit: .kilometers, fractionDigits: 1, locale: locale)
            }
            return string(meters, unit: .meters, fractionDigits: 0, locale: locale)
        case .imperial:
            let feet = meters * feetPerMeter
            if feet >= feetPerMile {
                return string(feet / feetPerMile, unit: .miles, fractionDigits: 1, locale: locale)
            }
            return string(feet, unit: .feet, fractionDigits: 0, locale: locale)
        }
    }

    private static func string(_ value: Double, unit: UnitLength, fractionDigits: Int, locale: Locale) -> String {
        Measurement(value: value, unit: unit).formatted(
            .measurement(
                width: .abbreviated,
                usage: .asProvided,
                numberFormatStyle: .number.precision(.fractionLength(fractionDigits))
            )
            .locale(locale)
        )
    }
}
