import SwiftUI

/// Container for the attendance home screen: hands the view models' state and closures to the
/// stateless content view. All three view models are owned by `RootView`.
struct AttendanceView: View {
    let viewModel: AttendanceViewModel
    let locationViewModel: LocationViewModel
    let permissionViewModel: LocationPermissionViewModel
    let onLocationPillTap: () -> Void
    let onAddWorksite: () -> Void
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        // The minute tick carries the date across midnight while the screen stays open.
        TimelineView(.everyMinute) { context in
            AttendanceContentView(
                uiState: viewModel.uiState,
                location: locationViewModel.uiState,
                onSetupLocation: permissionViewModel.onSetupRequested,
                onLocationPillTap: onLocationPillTap,
                onAddWorksite: onAddWorksite,
                onClockIn: viewModel.onClockIn,
                onClockOut: viewModel.onClockOut
            )
            .onChange(of: context.date) { _, _ in viewModel.refreshDate() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                viewModel.refreshDate()
                locationViewModel.onSceneBecameActive()
            }
        }
    }
}
