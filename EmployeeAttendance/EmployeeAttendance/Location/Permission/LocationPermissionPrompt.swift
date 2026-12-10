import Foundation

/// A rationale prompt the user can dismiss with "Maybe Later" (parity P3, P4).
nonisolated enum LocationPermissionPrompt: String, Sendable, Equatable, Hashable, Codable {
    /// Nothing granted yet: the "Enable Auto Clock-In?" rationale before the first system prompt.
    case enableForeground
    /// "While Using" is granted: offer the upgrade to Always.
    case upgradeToAlways

    /// Whether the action for `prompt` can only be completed in Settings, because the system will
    /// ignore another request (parity P4, P5). The single owner of the rule: the real repository and
    /// its test fake both call this, so they cannot drift apart.
    ///
    /// - `enableForeground`: access is denied or restricted.
    /// - `upgradeToAlways`: the Always request was already made once and access is still While Using.
    static func requiresSettings(
        for prompt: LocationPermissionPrompt,
        permission: LocationPermissionState,
        promptState: LocationPermissionPromptState
    ) -> Bool {
        switch prompt {
        case .enableForeground:
            permission.requiresSettings
        case .upgradeToAlways:
            permission.isDegraded && promptState.hasRequestedAlways
        }
    }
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
