import SwiftUI

/// Container for the attendance home screen: hands the view model's `uiState` and closures to the
/// stateless content view. The view model is owned by `RootView`.
struct AttendanceView: View {
    let viewModel: AttendanceViewModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        // The minute tick carries the date across midnight while the screen stays open.
        TimelineView(.everyMinute) { context in
            AttendanceContentView(
                uiState: viewModel.uiState,
                onClockIn: viewModel.onClockIn,
                onClockOut: viewModel.onClockOut
            )
            .onChange(of: context.date) { _, _ in viewModel.refreshDate() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { viewModel.refreshDate() }
        }
    }
}
