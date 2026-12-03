import Foundation

/// A rationale prompt the user can dismiss with "Maybe Later" (parity P3, P4).
nonisolated enum LocationPermissionPrompt: String, Sendable, Equatable, Hashable, Codable {
    /// Nothing granted yet: the "Enable Auto Clock-In?" rationale before the first system prompt.
    case enableForeground
    /// "While Using" is granted: offer the upgrade to Always.
    case upgradeToAlways
}

/// The persisted half of the permission flow (parity P4, P6): what the user has dismissed and
/// what the app has already asked. The system's own authorization lives in `LocationPermissionState`.
nonisolated struct LocationPermissionPromptState: Sendable, Equatable {
    /// Prompts the user answered "Maybe Later".
    var dismissedPrompts: Set<LocationPermissionPrompt> = []
    /// The Always upgrade has been requested once. iOS shows that prompt once per install, so after
    /// this only Settings can grant it (parity P4).
    var hasRequestedAlways = false
}
