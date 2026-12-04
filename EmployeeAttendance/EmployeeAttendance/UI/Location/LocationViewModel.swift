import Combine
import Foundation
import Observation

/// Backs the home screen's location control and the detail screen, and owns the foreground half of
/// the tracking pipeline: while the producer is `.foreground` (When In Use and an active worksite) it
/// runs the `ForegroundLocationCollector`, which publishes fixes into `LocationStateRepository`.
/// `LocationFeatureCoordinator` turns those into proximity.
///
/// Created once in `RootView` and shared by the attendance and detail destinations (overview
/// section 5), so there is one collector. It never runs the collector under `.always`: the background
/// session already supplies fixes, and a second stream would duplicate it (parity N2). The producer
/// rule lives in `LocationProducer.select`; this view model only asks it, through
/// `LocationUiState.producer`.
///
/// The manual clock buttons stay in `AttendanceViewModel`, which already owns the record they write
/// and the F8 display rule (`AttendanceUiState`), so neither is duplicated here.
@Observable
final class LocationViewModel {
    private(set) var uiState = LocationUiState()

    @ObservationIgnored private let collector: any ForegroundLocationCollector
    // Owned by this view model: the subscription ends when it is deallocated, so no repository keeps
    // it alive. The sink holds `self` weakly.
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()

    static func make(_ container: AppContainer) -> LocationViewModel {
        LocationViewModel(
            workLocationRepository: container.workLocationRepository,
            permissionRepository: container.locationPermissionRepository,
            locationState: container.locationStateRepository,
            attendanceRepository: container.attendanceRepository,
            proximity: container.proximityRepository.proximity,
            collector: container.makeForegroundLocationCollector()
        )
    }

    /// - Parameter proximity: the current proximity, replayed on subscription
    ///   (`ProximityRepository.proximity`).
    init(
        workLocationRepository: any WorkLocationRepository,
        permissionRepository: any LocationPermissionRepository,
        locationState: any LocationStateRepository,
        attendanceRepository: any AttendanceRepository,
        proximity: AnyPublisher<ProximityState, Never>,
        collector: any ForegroundLocationCollector
    ) {
        self.collector = collector
        // CombineLatest tops out at four inputs, so the six are combined in two groups.
        let worksite = Publishers.CombineLatest3(
            workLocationRepository.activeWorkLocation,
            proximity,
            locationState.trackingStatus
        )
        let device = Publishers.CombineLatest3(
            permissionRepository.permission,
            locationState.latestLocation,
            attendanceRepository.attendance
        )
        Publishers.CombineLatest(worksite, device)
            .sink { [weak self] worksite, device in
                self?.apply(
                    active: worksite.0, proximity: worksite.1, status: worksite.2,
                    permission: device.0, latest: device.1, attendance: device.2
                )
            }
            .store(in: &cancellables)
    }

    isolated deinit {
        collector.stop()
    }

    /// The scene became active: reopen the foreground stream if it ended on its own while away.
    func onSceneBecameActive() {
        reconcileCollector()
    }

    private func apply(
        active: WorkLocation?,
        proximity: ProximityState,
        status: TrackingStatus,
        permission: LocationPermissionState,
        latest: LocationSample?,
        attendance: [String: LocationAttendance]
    ) {
        // The record the detail screen shows is the active worksite's.
        let record = active.flatMap { attendance[$0.id] } ?? LocationAttendance()
        let updated = LocationUiState(
            activeWorkLocation: active,
            proximity: proximity,
            trackingStatus: status,
            permission: permission,
            latestLocation: latest,
            record: record
        )
        let producerChanged = updated.producer != uiState.producer
        if updated != uiState { uiState = updated }
        // A fix arriving changes nothing about the producer, so only a change acts. The state
        // before the first apply has producer `.none`, so a collector is never started needlessly.
        if producerChanged { reconcileCollector() }
    }

    private func reconcileCollector() {
        switch uiState.producer {
        case .foreground:
            collector.start()
        case .background, .none:
            collector.stop()
        }
    }
}
