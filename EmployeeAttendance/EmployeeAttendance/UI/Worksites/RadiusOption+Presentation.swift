import Foundation

/// How a radius preset reads on screen (W4). The distance is rendered in the user's measurement system.
extension RadiusOption {
    var label: LocalizedStringResource {
        switch self {
        case .near: LocalizedStringResource("worksites.radius.near")
        case .default: LocalizedStringResource("worksites.radius.default")
        case .distant: LocalizedStringResource("worksites.radius.distant")
        }
    }

    var helper: LocalizedStringResource {
        let distance = DistanceFormatter.format(meters: meters)
        switch self {
        case .near: return LocalizedStringResource("worksites.radius.helper.near \(distance)")
        case .default: return LocalizedStringResource("worksites.radius.helper.default \(distance)")
        case .distant: return LocalizedStringResource("worksites.radius.helper.distant \(distance)")
        }
    }
}
