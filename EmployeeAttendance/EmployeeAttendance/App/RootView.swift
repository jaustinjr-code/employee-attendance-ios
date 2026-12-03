import SwiftUI

/// The one navigation root. The attendance screen is the stack's root; further screens are `Route`
/// cases handled in `navigationDestination(for:)`.
struct RootView: View {
    @State private var path: [Route] = []
    /// Created once, on first use. `State(initialValue:)` would re-run `make` on every `RootView` init.
    @State private var viewModels: ViewModels

    init(container: AppContainer) {
        _viewModels = State(initialValue: ViewModels(container: container))
    }

    @MainActor
    private final class ViewModels {
        private let container: AppContainer
        init(container: AppContainer) { self.container = container }
        lazy var attendance = AttendanceViewModel.make(container)
        /// One instance shared by every destination (overview section 5).
        lazy var locationPermission = LocationPermissionViewModel.make(container)
    }

    var body: some View {
        NavigationStack(path: $path) {
            AttendanceView(viewModel: viewModels.attendance, permissionViewModel: viewModels.locationPermission)
                .navigationTitle(Text(LocalizedStringResource("attendance.title")))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            // The profile screen is not specified yet (Android's button is a no-op too).
                        } label: {
                            Label(LocalizedStringResource("main.profileButton.label"), systemImage: "person.crop.circle")
                        }
                        .frame(minWidth: Theme.Size.minTapTarget, minHeight: Theme.Size.minTapTarget)
                        .accessibilityIdentifier(AccessibilityID.Main.profileButton)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            path.append(.settings)
                        } label: {
                            Label(LocalizedStringResource("main.settingsButton.label"), systemImage: "gearshape")
                        }
                        .frame(minWidth: Theme.Size.minTapTarget, minHeight: Theme.Size.minTapTarget)
                        .accessibilityIdentifier(AccessibilityID.Main.settingsButton)
                    }
                }
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .settings:
                        SettingsView()
                    }
                }
        }
        .locationPermissionHost(viewModel: viewModels.locationPermission)
    }
}
