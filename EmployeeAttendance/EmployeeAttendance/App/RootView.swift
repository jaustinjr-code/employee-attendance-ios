import SwiftUI

/// The one navigation root. The attendance screen is the stack's root; further screens are `Route`
/// cases handled in `navigationDestination(for:)`.
struct RootView: View {
    @State private var path: [Route] = []
    @Environment(\.scenePhase) private var scenePhase
    /// Created once, on first use. `State(initialValue:)` would re-run `make` on every `RootView` init.
    @State private var viewModels: ViewModels
    /// The launch intro, decided once when the first scene is built so it is there from the first frame.
    /// `nil` once it has finished, been skipped by a tap, or was never wanted.
    @State private var introPlan: IntroPolicy.Plan?
    private let introExposedForTesting: Bool

    init(container: AppContainer) {
        let viewModels = ViewModels(container: container)
        _viewModels = State(initialValue: viewModels)
        // The rationale presents at launch when the permission view model has a dialog to show. Ask it,
        // so this view reads view models only and the rule stays in one place.
        let promptDue = viewModels.locationPermission.uiState.dialog != nil
        let context = IntroPolicy.Context.current(permissionPromptDue: promptDue)
        let plan = IntroPolicy.plan(context)
        _introPlan = State(initialValue: plan == .skip ? nil : plan)
        introExposedForTesting = context.testingIntroRequested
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
                            SettingsView(viewModel: viewModel, onOpenLegalDocument: { path.append(.legalDocument(id: $0)) })
                        }
                    case .legalDocument(let id):
                        LazyViewModelHost(make: { LegalDocumentViewModel.make(viewModels.container, documentId: id) }) { viewModel in
                            LegalDocumentView(viewModel: viewModel)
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
        // The foreground collector runs only while the scene is active, wherever the user is in the stack.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                viewModels.location.onSceneBecameActive()
            } else {
                viewModels.location.onSceneBecameInactive()
            }
        }
        .overlay {
            if let introPlan {
                IntroOverlayView(plan: introPlan, exposedForTesting: introExposedForTesting) {
                    self.introPlan = nil
                }
                .transition(.opacity)
            }
        }
    }
}
