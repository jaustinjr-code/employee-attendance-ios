import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct ProtectedDataReseederTests {
    @MainActor private final class Recorder: Reseedable {
        let name: String
        let log: Log
        init(_ name: String, _ log: Log) {
            self.name = name
            self.log = log
        }
        func reseed() { log.entries.append(name) }
    }

    @MainActor private final class Log {
        var entries: [String] = []
    }

    @Test func reseedsEveryTargetInTheGivenOrderOnEachSignal() {
        let signal = FakeProtectedDataSignal()
        let log = Log()
        let targets = ["worksites", "clock", "attendance", "permission", "privacy", "proximity"].map { Recorder($0, log) }
        let reseeder = ProtectedDataReseeder(signal: signal, reseedables: targets)

        signal.fire()
        signal.fire()

        #expect(log.entries == targets.map(\.name) + targets.map(\.name))
        _ = reseeder
    }

    @Test func holdsExactlyOneSubscription() {
        let signal = FakeProtectedDataSignal()
        let log = Log()
        let targets = (0..<5).map { Recorder("\($0)", log) }
        let reseeder = ProtectedDataReseeder(signal: signal, reseedables: targets)
        #expect(signal.activeSubscriptionCount == 1)
        _ = reseeder
    }

    @Test func stopsListeningWhenReleased() {
        let signal = FakeProtectedDataSignal()
        let log = Log()
        let target = Recorder("a", log)
        do {
            _ = ProtectedDataReseeder(signal: signal, reseedables: [target])
        }
        signal.fire()
        #expect(log.entries.isEmpty)
        #expect(signal.activeSubscriptionCount == 0)
    }

    @Test func holdsTargetsWeakly() {
        let signal = FakeProtectedDataSignal()
        let log = Log()
        weak var weakTarget: Recorder?
        let survivor = Recorder("survivor", log)
        let reseeder = ProtectedDataReseeder(signal: signal, reseedables: [survivor, {
            let temporary = Recorder("temporary", log)
            weakTarget = temporary
            return temporary
        }()])

        #expect(weakTarget == nil) // Not retained by the reseeder.
        signal.fire()

        #expect(log.entries == ["survivor"]) // The released one is skipped, the rest still run.
        _ = reseeder
    }

    @Test func reseedingIsANoOpForHealthyStores() throws {
        let store = InMemorySecureStore()
        let signal = FakeProtectedDataSignal()
        let repo = DefaultWorkLocationRepository(store: store)
        repo.registerWorkLocation(try WorkLocation(id: "a", name: "a", latitude: 1, longitude: 2, radiusMeters: 100))
        signal.drive(repo)

        signal.fire()

        #expect(repo.currentWorkLocations.map(\.id) == ["a"])
    }
}
