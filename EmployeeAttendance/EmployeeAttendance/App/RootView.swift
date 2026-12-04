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
        let container: AppContainer
        init(container: AppContainer) { self.container = container }
        lazy var attendance = AttendanceViewModel.make(container)
        /// One instance shared by the attendance and detail destinations (overview section 5): the one
        /// foreground collector lives here.
        lazy var location = LocationViewModel.make(container)
        /// One instance shared by every destination (overview section 5).
        lazy var locationPermission = LocationPermissionViewModel.make(container)
    }

    var body: some View {
        NavigationStack(path: $path) {
            AttendanceView(
                viewModel: viewModels.attendance,
                locationViewModel: viewModels.location,
                permissionViewModel: viewModels.locationPermission,
                onLocationPillTap: { path.append(.locationDetail) },
                onAddWorksite: { path.append(.worksiteRegistration) }
            )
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
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button {
                            path.append(.worksites)
                        } label: {
                            Label(LocalizedStringResource("main.worksitesButton.label"), systemImage: "mappin.and.ellipse")
                        }
                        .frame(minWidth: Theme.Size.minTapTarget, minHeight: Theme.Size.minTapTarget)
                        .accessibilityIdentifier(AccessibilityID.Main.worksitesButton)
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
                        LazyViewModelHost(make: { SettingsViewModel.make(viewModels.container) }) { viewModel in
                            SettingsView(viewModel: viewModel)
                        }
                    case .locationDetail:
                        LocationDetailView(
                            viewModel: viewModels.location,
                            onManageWorksites: { path.append(.worksites) }
                        )
                    case .worksites:
                        LazyViewModelHost(make: { WorksitesViewModel.make(viewModels.container) }) { viewModel in
                            WorksitesView(viewModel: viewModel, onAdd: { path.append(.worksiteRegistration) })
                        }
                    case .worksiteRegistration:
                        LazyViewModelHost(make: { WorksiteRegistrationViewModel.make(viewModels.container) }) { viewModel in
                            WorksiteRegistrationView(viewModel: viewModel, onSaved: { _ = path.popLast() })
                        }
                    }
                }
        }
        .locationPermissionHost(viewModel: viewModels.locationPermission)
    }
}
