import SwiftUI

/// The worksite list screen, stateless: the list (or the empty message), the add button, and the
/// confirmation that switching the active worksite clocks the user out (W2).
struct WorksitesContentView: View {
    let uiState: WorksitesUiState
    let onAdd: () -> Void
    let onSetActive: (String) -> Void
    let onConfirmSwitchActive: (String) -> Void
    let onDismissSwitch: () -> Void
    let onRemove: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.medium) {
                if uiState.worksites.isEmpty {
                    Text(LocalizedStringResource("worksites.empty"))
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.Palette.secondaryText)
                        .multilineTextAlignment(.center)
                        .padding(Theme.Spacing.large)
                        .accessibilityIdentifier(AccessibilityID.Worksites.empty)
                } else {
                    ForEach(uiState.worksites) { worksite in
                        WorksiteRowView(
                            worksite: worksite,
                            isActive: worksite.id == uiState.activeId,
                            onSetActive: { onSetActive(worksite.id) },
                            onRemove: { onRemove(worksite.id) }
                        )
                    }
                }
            }
            .padding(Theme.Spacing.large)
        }
        .background(Theme.Palette.background)
        .safeAreaInset(edge: .bottom) {
            Button(action: onAdd) {
                Label {
                    Text(LocalizedStringResource("worksites.add.button"))
                } icon: {
                    Image(systemName: "plus")
                        .accessibilityHidden(true) // Decorative: the label carries the meaning.
                }
                .font(Theme.Typography.button)
                .frame(maxWidth: .infinity, minHeight: Theme.Size.minTapTarget)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.Palette.accent)
            .foregroundStyle(Theme.Palette.onAccent)
            .padding(Theme.Spacing.large)
            .background(.bar)
            .accessibilityIdentifier(AccessibilityID.Worksites.addButton)
        }
        .alert(
            Text(LocalizedStringResource("worksites.switch.title")),
            isPresented: Binding(
                get: { uiState.pendingSwitch != nil },
                set: { if !$0 { onDismissSwitch() } }
            ),
            presenting: uiState.pendingSwitch
        ) { pending in
            Button(role: .cancel, action: onDismissSwitch) {
                Text(LocalizedStringResource("worksites.switch.cancel"))
            }
            .accessibilityIdentifier(AccessibilityID.Worksites.switchCancel)
            Button {
                onConfirmSwitchActive(pending.targetId)
            } label: {
                Text(LocalizedStringResource("worksites.switch.confirm"))
            }
            .accessibilityIdentifier(AccessibilityID.Worksites.switchConfirm)
        } message: { pending in
            Text(LocalizedStringResource("worksites.switch.message \(pending.currentName) \(pending.targetName)"))
        }
    }
}

#if DEBUG
extension WorksitesUiState {
    static let previewEmpty = WorksitesUiState()

    static let previewList: WorksitesUiState = {
        let warehouse = try! WorkLocation( // Safe: constants that pass validation, preview only.
            id: "preview-warehouse", name: "Warehouse", latitude: 37.80, longitude: -122.27, radiusMeters: 600
        )
        return WorksitesUiState(
            worksites: [LocationUiState.previewWorksite, warehouse],
            activeId: LocationUiState.previewWorksite.id
        )
    }()
}

#Preview("Light") {
    NavigationStack {
        WorksitesContentView(
            uiState: .previewList, onAdd: {}, onSetActive: { _ in },
            onConfirmSwitchActive: { _ in }, onDismissSwitch: {}, onRemove: { _ in }
        )
    }
}

#Preview("Dark") {
    NavigationStack {
        WorksitesContentView(
            uiState: .previewList, onAdd: {}, onSetActive: { _ in },
            onConfirmSwitchActive: { _ in }, onDismissSwitch: {}, onRemove: { _ in }
        )
    }
    .preferredColorScheme(.dark)
}

#Preview("Light, empty") {
    NavigationStack {
        WorksitesContentView(
            uiState: .previewEmpty, onAdd: {}, onSetActive: { _ in },
            onConfirmSwitchActive: { _ in }, onDismissSwitch: {}, onRemove: { _ in }
        )
    }
}

#Preview("Dark, large text") {
    NavigationStack {
        WorksitesContentView(
            uiState: .previewList, onAdd: {}, onSetActive: { _ in },
            onConfirmSwitchActive: { _ in }, onDismissSwitch: {}, onRemove: { _ in }
        )
    }
    .dynamicTypeSize(.accessibility3)
    .preferredColorScheme(.dark)
}
#endif
