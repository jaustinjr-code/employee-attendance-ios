import Combine
import Foundation
import Testing
@testable import EmployeeAttendance

@MainActor
struct DefaultAttendanceRepositoryTests {
    private func date(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: seconds) }

    private func makeRepo(
        store: InMemorySecureStore = InMemorySecureStore(),
        remote: any AttendanceRemoteDataSource = StubAttendanceRemoteDataSource(),
        now: @escaping () -> Date = { Date(timeIntervalSince1970: 0) }
    ) -> DefaultAttendanceRepository {
        DefaultAttendanceRepository(store: store, remote: remote, now: now)
    }

    @Test func recordClockInExposesLatestPerLocation() {
        let repo = makeRepo()
        repo.recordClockIn(locationId: "site-a", source: .auto, at: date(1_000))
        repo.recordClockIn(locationId: "site-a", source: .auto, at: date(3_000))
        repo.recordClockIn(locationId: "site-b", source: .auto, at: date(2_000))

        #expect(repo.currentAttendance["site-a"]?.lastClockIn == date(3_000))
        #expect(repo.currentAttendance["site-b"]?.lastClockIn == date(2_000))
    }

    @Test func clockOutIsTrackedWithItsSource() {
        let repo = makeRepo()
        repo.recordClockOut(locationId: "site-a", source: .manual, at: date(9_000))
        #expect(repo.currentAttendance["site-a"]?.lastClockOut == date(9_000))
        #expect(repo.currentAttendance["site-a"]?.lastClockOutManual == true)
    }

    @Test func automaticClockOutIsNotFlaggedManual() {
        let repo = makeRepo()
        repo.recordClockOut(locationId: "site-a", source: .auto, at: date(9_000))
        #expect(repo.currentAttendance["site-a"]?.lastClockOutManual == false)
    }

    @Test func isClockedInFollowsLatestEvent() {
        let repo = makeRepo()
        repo.recordClockIn(locationId: "a", source: .manual, at: date(1))
        #expect(repo.currentAttendance["a"]?.isClockedIn == true)
        repo.recordClockOut(locationId: "a", source: .manual, at: date(2))
        #expect(repo.currentAttendance["a"]?.isClockedIn == false)
        repo.recordClockIn(locationId: "a", source: .manual, at: date(3))
        #expect(repo.currentAttendance["a"]?.isClockedIn == true)
    }

    @Test func eventsArePersistedAndSeedStateOnConstruction() {
        let store = InMemorySecureStore()
        makeRepo(store: store).recordClockIn(locationId: "site-a", source: .manual, at: date(4_000))

        let reloaded = makeRepo(store: store)

        #expect(reloaded.currentAttendance["site-a"]?.lastClockIn == date(4_000))
    }

    @Test func undoLastRemovesMostRecentEventForThatLocationOnly() {
        let repo = makeRepo()
        repo.recordClockIn(locationId: "site-a", source: .auto, at: date(1_000))
        repo.recordClockIn(locationId: "site-b", source: .auto, at: date(2_000))
        repo.recordClockIn(locationId: "site-a", source: .auto, at: date(3_000))

        repo.undoLast(locationId: "site-a")

        #expect(repo.currentAttendance["site-a"]?.lastClockIn == date(1_000))
        #expect(repo.currentAttendance["site-b"]?.lastClockIn == date(2_000))
    }

    @Test func undoLastWithNothingToUndoIsNoOp() {
        let repo = makeRepo()
        repo.undoLast(locationId: "unknown")
        #expect(repo.currentAttendance.isEmpty)
    }

    @Test func undoLastOfOnlyClockInLeavesNoClockIn() {
        let repo = makeRepo()
        repo.recordClockIn(locationId: "site-a", source: .auto, at: date(1_000))
        repo.undoLast(locationId: "site-a")
        #expect(repo.currentAttendance["site-a"]?.lastClockIn == nil)
    }

    @Test func clearAllDeletesEverythingIncludingPersisted() {
        let store = InMemorySecureStore()
        let repo = makeRepo(store: store)
        repo.recordClockIn(locationId: "site-a", source: .auto, at: date(1_000))
        repo.recordClockOut(locationId: "site-b", source: .auto, at: date(2_000))

        repo.clearAll()

        #expect(repo.currentAttendance.isEmpty)
        #expect(makeRepo(store: store).currentAttendance.isEmpty)
    }

    @Test func generalTimeclockWorksWithNoWorksite() {
        let repo = makeRepo()
        repo.recordClockIn(locationId: AttendanceLocationID.generalTimeclock, source: .manual, at: date(5))
        #expect(repo.currentAttendance[AttendanceLocationID.generalTimeclock]?.isClockedIn == true)
        #expect(AttendanceLocationID.generalTimeclock == "__general_timeclock__")
    }

    @Test func omittedDateUsesInjectedClock() {
        let repo = makeRepo(now: { Date(timeIntervalSince1970: 777) })
        repo.recordClockIn(locationId: "a")
        #expect(repo.currentAttendance["a"]?.lastClockIn == date(777))
    }

    @Test func corruptStoreSeedsEmptyLog() {
        let store = InMemorySecureStore()
        store.setRawData(Data("garbage".utf8), forKey: DefaultAttendanceRepository.storeKey)
        #expect(makeRepo(store: store).currentAttendance.isEmpty)
    }

    @Test func publisherEmitsOnlyWhenDerivedStateChanges() {
        let repo = makeRepo()
        var emissions = 0
        let cancellable = repo.attendance.sink { _ in emissions += 1 }
        repo.undoLast(locationId: "nothing") // no change
        repo.recordClockIn(locationId: "a", source: .auto, at: date(1))
        withExtendedLifetime(cancellable) {}
        #expect(emissions == 2) // replayed initial + one change
    }

    @Test func eventsAreMirroredToRemoteAndFailuresAreContained() async {
        let remote = FakeAttendanceRemoteDataSource()
        remote.shouldFail = true
        let repo = makeRepo(remote: remote)

        repo.recordClockIn(locationId: "a", source: .auto, at: date(1))
        repo.undoLast(locationId: "a")
        await repo.waitForRemoteSync()

        #expect(remote.pushed.count == 1)
        #expect(remote.deleted == remote.pushed)
        #expect(repo.currentAttendance.isEmpty)
    }

    @Test func fakeAndRealRepositoriesShareTheProtocolSurface() {
        let repos: [any AttendanceRepository] = [makeRepo(), FakeAttendanceRepository()]
        for repo in repos {
            repo.recordClockIn(locationId: "a", source: .manual)
        }
    }

    // MARK: Unreadable store

    private let key = DefaultAttendanceRepository.storeKey

    private func makeDegraded() throws -> (repo: DefaultAttendanceRepository, store: InMemorySecureStore, signal: FakeProtectedDataSignal, original: Data) {
        let store = InMemorySecureStore()
        let seeding = makeRepo(store: store)
        seeding.recordClockIn(locationId: "a", source: .manual, at: date(1))
        let original = try #require(store.rawData(forKey: key))
        store.setUnavailable(true, forKey: key)
        let signal = FakeProtectedDataSignal()
        let repo = DefaultAttendanceRepository(store: store)
        signal.drive(repo)
        return (repo, store, signal, original)
    }

    @Test func anAttendanceLogIsNotOverwrittenWhenUnreadable() throws {
        let (degraded, store, _, original) = try makeDegraded()

        degraded.recordClockIn(locationId: "b", source: .manual, at: date(2))

        #expect(degraded.currentAttendance["b"]?.isClockedIn == true) // works in memory
        #expect(store.rawData(forKey: key) == original)
    }

    @Test func reseedMergesStoredEventsFirstThenEventsRecordedWhileDegraded() throws {
        let (degraded, store, signal, _) = try makeDegraded()
        degraded.recordClockOut(locationId: "a", source: .auto, at: date(5))
        degraded.recordClockIn(locationId: "b", source: .auto, at: date(6))

        store.setUnavailable(false, forKey: key)
        signal.fire()

        #expect(degraded.currentAttendance["a"]?.lastClockIn == date(1)) // stored history is back
        #expect(degraded.currentAttendance["a"]?.lastClockOut == date(5)) // nothing recorded while degraded was lost
        #expect(degraded.currentAttendance["b"]?.lastClockIn == date(6))
        let reloaded = makeRepo(store: store)
        #expect(reloaded.currentAttendance == degraded.currentAttendance) // and it was written back
    }

    @Test func reseedWhileStillUnreadableChangesNothing() throws {
        let (degraded, store, signal, original) = try makeDegraded()
        degraded.recordClockIn(locationId: "b", source: .manual, at: date(2))

        signal.fire()

        #expect(degraded.currentAttendance["a"] == nil)
        #expect(store.rawData(forKey: key) == original)
    }

    @Test func reseedResetsTheLatchSoLaterEventsPersist() throws {
        let (degraded, store, signal, _) = try makeDegraded()
        store.setUnavailable(false, forKey: key)
        signal.fire()

        degraded.recordClockIn(locationId: "c", source: .manual, at: date(9))

        #expect(makeRepo(store: store).currentAttendance["c"]?.lastClockIn == date(9))
    }

    @Test func undoWhileDegradedOnlyRemovesInMemoryEventsAndSurvivesReseed() throws {
        let (degraded, store, signal, _) = try makeDegraded()
        degraded.recordClockIn(locationId: "b", source: .manual, at: date(2))
        degraded.undoLast(locationId: "b")

        store.setUnavailable(false, forKey: key)
        signal.fire()

        #expect(degraded.currentAttendance["b"] == nil)
        #expect(degraded.currentAttendance["a"]?.lastClockIn == date(1))
    }

    @Test func clearAllWhileDegradedRemovesTheUnreadableEntryAndPersistsAgain() throws {
        let (degraded, store, _, original) = try makeDegraded()

        degraded.clearAll()
        store.setUnavailable(false, forKey: key)

        #expect(store.rawData(forKey: key) != original)
        #expect(makeRepo(store: store).currentAttendance.isEmpty) // the old log is gone for good
        degraded.recordClockIn(locationId: "c", source: .manual, at: date(9))
        #expect(makeRepo(store: store).currentAttendance["c"]?.lastClockIn == date(9))
    }
}
