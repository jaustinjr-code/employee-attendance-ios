import Foundation

/// How a proximity state reads on screen. Each state has its own icon and its own words, so the
/// state is never carried by color alone.
extension ProximityState {
    var symbolName: String {
        switch self {
        case .inside: "checkmark.circle.fill"
        case .outside: "location.circle"
        case .unknown: "questionmark.circle"
        }
    }

    var label: LocalizedStringResource {
        switch self {
        case .inside: LocalizedStringResource("location.status.inside")
        case .outside: LocalizedStringResource("location.status.outside")
        case .unknown: LocalizedStringResource("location.status.unknown")
        }
    }
}
