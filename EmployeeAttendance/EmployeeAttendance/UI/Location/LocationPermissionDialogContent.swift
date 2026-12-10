import Foundation

/// The copy and actions of one rationale dialog. Pure data, so the choice of copy is testable and the
/// dialog view stays stateless.
struct LocationPermissionDialogContent: Equatable, Identifiable {
    var id: LocationPermissionPrompt { prompt }

    let prompt: LocationPermissionPrompt
    let title: LocalizedStringResource
    let message: LocalizedStringResource
    let confirmLabel: LocalizedStringResource
    let dismissLabel: LocalizedStringResource

    /// - Parameters:
    ///   - requiresSettings: the OS will not show its own prompt for this step, so the primary action
    ///     opens Settings instead.
    static func make(prompt: LocationPermissionPrompt, requiresSettings: Bool) -> LocationPermissionDialogContent {
        let dismiss = LocalizedStringResource("location.permission.dismiss")
        switch prompt {
        case .enableForeground:
            return LocationPermissionDialogContent(
                prompt: prompt,
                title: LocalizedStringResource("location.permission.enable.title"),
                message: requiresSettings
                    ? LocalizedStringResource("location.permission.blocked.body")
                    : LocalizedStringResource("location.permission.enable.body"),
                confirmLabel: requiresSettings
                    ? LocalizedStringResource("location.permission.openSettings")
                    : LocalizedStringResource("location.permission.enable.confirm"),
                dismissLabel: dismiss
            )
        case .upgradeToAlways:
            return LocationPermissionDialogContent(
                prompt: prompt,
                title: LocalizedStringResource("location.permission.upgrade.title"),
                message: LocalizedStringResource("location.permission.upgrade.body"),
                confirmLabel: requiresSettings
                    ? LocalizedStringResource("location.permission.openSettings")
                    : LocalizedStringResource("location.permission.upgrade.confirm"),
                dismissLabel: dismiss
            )
        }
    }
}
