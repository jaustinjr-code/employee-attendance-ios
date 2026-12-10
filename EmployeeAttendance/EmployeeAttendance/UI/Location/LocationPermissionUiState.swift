import Foundation

/// Everything the permission flow renders: the system authorization, the persisted prompt state, and
/// the dialog that results. Raw fields plus derived rules, so views never re-derive policy.
struct LocationPermissionUiState: Equatable {
    var permission: LocationPermissionState = .notDetermined
    var promptState = LocationPermissionPromptState()
    /// A worksite is active. The Always upgrade is offered only then (App Review 5.1.5: ask for access
    /// when the feature needs it).
    var hasActiveWorksite = false

    /// The rationale dialog to display, or nil. Policy lives in `computePrompt` (Android parity).
    var visiblePrompt: LocationPermissionPrompt? {
        Self.computePrompt(permission: permission, dismissed: promptState.dismissedPrompts, hasActiveWorksite: hasActiveWorksite)
    }

    /// Whether to surface the persistent "limited access" notice.
    var showDegradedNotice: Bool { permission.isDegraded }

    /// The "Enable" action must go to Settings, not the system prompt (P5). Copied from
    /// `LocationPermissionRepository.requiresSettings(for:)`, the single owner of this rule.
    var requiresSettingsForForeground = false

    /// The upgrade action must go to Settings: the one Always request was already made (P4). Copied
    /// from `LocationPermissionRepository.requiresSettings(for:)`.
    var requiresSettingsForUpgrade = false

    /// The dialog for `visiblePrompt`, with copy and button labels chosen for the Settings path.
    var dialog: LocationPermissionDialogContent? {
        guard let prompt = visiblePrompt else { return nil }
        switch prompt {
        case .enableForeground:
            return .make(prompt: prompt, requiresSettings: requiresSettingsForForeground)
        case .upgradeToAlways:
            return .make(prompt: prompt, requiresSettings: requiresSettingsForUpgrade)
        }
    }

    /// Which rationale prompt, if any, applies. `enableForeground` while nothing is granted and not
    /// dismissed. `upgradeToAlways` only from While Using (iOS models Always as a separate grant, so
    /// the upgrade always exists), not dismissed, and only once a worksite is active.
    static func computePrompt(
        permission: LocationPermissionState,
        dismissed: Set<LocationPermissionPrompt>,
        hasActiveWorksite: Bool
    ) -> LocationPermissionPrompt? {
        if !permission.isGranted, !dismissed.contains(.enableForeground) { return .enableForeground }
        if permission.isDegraded, hasActiveWorksite, !dismissed.contains(.upgradeToAlways) { return .upgradeToAlways }
        return nil
    }
}

/// What the view layer must do after the user confirms a dialog, because only it may leave the app.
enum LocationPermissionConfirmOutcome: Equatable {
    /// The request went to the system (or nothing was needed). The view does nothing more.
    case handled
    /// The system will not prompt. The view opens the app's Settings page.
    case openSettings
}
