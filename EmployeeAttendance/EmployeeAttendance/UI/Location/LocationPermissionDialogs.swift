import SwiftUI

/// Presents the rationale dialog for `content` as a sheet, or nothing when it is nil. Stateless: it
/// renders what it is given and reports the two choices through closures.
///
/// The sheet cannot be swiped away (`interactiveDismissDisabled`), so its two buttons are the only
/// exits and each reports exactly once. The binding's setter ignores the system's dismissal: the
/// state that hides the sheet is the view model's, driven by those reports.
struct LocationPermissionDialogs: ViewModifier {
    let content: LocationPermissionDialogContent?
    let onConfirm: (LocationPermissionPrompt) -> Void
    let onDismiss: (LocationPermissionPrompt) -> Void

    func body(content view: Content) -> some View {
        view.sheet(item: Binding(get: { content }, set: { _ in })) { dialog in
            LocationPermissionDialogView(
                content: dialog,
                onConfirm: { onConfirm(dialog.prompt) },
                onDismiss: { onDismiss(dialog.prompt) }
            )
            .presentationDetents([.medium, .large])
            .interactiveDismissDisabled()
        }
    }
}

extension View {
    func locationPermissionDialogs(
        content: LocationPermissionDialogContent?,
        onConfirm: @escaping (LocationPermissionPrompt) -> Void,
        onDismiss: @escaping (LocationPermissionPrompt) -> Void
    ) -> some View {
        modifier(LocationPermissionDialogs(content: content, onConfirm: onConfirm, onDismiss: onDismiss))
    }
}
