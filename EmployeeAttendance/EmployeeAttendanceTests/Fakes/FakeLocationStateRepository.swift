import Combine
import Foundation
@testable import EmployeeAttendance

/// A `LocationStateRepository` for consumers' tests. Records every publish and status update.
@MainActor final class FakeLocationStateRepository: LocationStateRepository {
    private let locationSubject: CurrentValueSubject<LocationSample?, Never>
    private let statusSubject: CurrentValueSubject<TrackingStatus, Never>

    var latestLocation: AnyPublisher<LocationSample?, Never> { locationSubject.eraseToAnyPublisher() }
    var currentLatestLocation: LocationSample? { locationSubject.value }
    var trackingStatus: AnyPublisher<TrackingStatus, Never> { statusSubject.eraseToAnyPublisher() }
    var currentTrackingStatus: TrackingStatus { statusSubject.value }

    private(set) var published: [LocationSample] = []
    private(set) var statusUpdates: [TrackingStatus] = []

    init(location: LocationSample? = nil, status: TrackingStatus = .stopped) {
        locationSubject = CurrentValueSubject(location)
        statusSubject = CurrentValueSubject(status)
    }

    func publishLocation(_ sample: LocationSample) {
        published.append(sample)
        locationSubject.send(sample)
    }

    func updateStatus(_ status: TrackingStatus) {
        statusUpdates.append(status)
        statusSubject.send(status)
    }
}
