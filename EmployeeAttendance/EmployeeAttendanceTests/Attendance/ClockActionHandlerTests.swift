import Foundation
import Testing
import UserNotifications
@testable import EmployeeAttendance

@MainActor
struct ClockActionHandlerTests {
    private let when = Date(timeIntervalSince1970: 1_700_000_123)

    private let tap = Date(timeIntervalSince1970: 1_700_009_999)

    /// The handler over a fake log, with "office" registered and the log showing `latest` for it.
    private func make(
        latest: LocationAttendance? = LocationAttendance(lastClockIn: Date(timeIntervalSince1970: 1_700_000_123)),
        registered: [String] = ["office"]
    ) -> (ClockActionHandler, FakeAttendanceRepository) {
        let attendance = FakeAttendanceRepository(attendance: latest.map { ["office": $0] } ?? [:])
        let workLocations = DefaultWorkLocationRepository(store: InMemorySecureStore())
        for id in registered {
            // swiftlint:disable:next force_try
            workLocations.registerWorkLocation(try! WorkLocation(id: id, name: id, latitude: 1, longitude: 2, radiusMeters: 100))
        }
        let tap = tap
        return (ClockActionHandler(attendanceRepository: attendance, workLocationRepository: workLocations, now: { tap }), attendance)
    }

    private func payload(_ type: ClockType) -> ClockNotificationPayload {
        ClockNotificationPayload(locationId: "office", type: type, timestamp: when, source: .auto)
    }

    @Test func undoReversesTheWorksitesLastEvent() {
        let (handler, attendance) = make()
        handler.handle(actionIdentifier: ClockNotificationIdentifiers.undoAction, payload: payload(.clockIn))
        #expect(attendance.undoneLocationIds == ["office"])
        #expect(attendance.recordedClockIns.isEmpty)
    }

    @Test func undoIsANoOpWhenTheLatestEventIsNoLongerTheNotifiedOne() {
        // Notified clock-in at `when`; the user has since clocked out.
        let (afterClockOut, attendance1) = make(latest: LocationAttendance(
            lastClockIn: when, lastClockOut: when.addingTimeInterval(600)
        ))
        afterClockOut.handle(actionIdentifier: ClockNotificationIdentifiers.undoAction, payload: payload(.clockIn))
        #expect(attendance1.undoneLocationIds.isEmpty)

        // Same type, different time: a newer event replaced it.
        let (newer, attendance2) = make(latest: LocationAttendance(lastClockIn: when.addingTimeInterval(600)))
        newer.handle(actionIdentifier: ClockNotificationIdentifiers.undoAction, payload: payload(.clockIn))
        #expect(attendance2.undoneLocationIds.isEmpty)

        // Nothing recorded at all (for example the data was erased).
        let (empty, attendance3) = make(latest: nil)
        empty.handle(actionIdentifier: ClockNotificationIdentifiers.undoAction, payload: payload(.clockIn))
        #expect(attendance3.undoneLocationIds.isEmpty)
    }

    @Test func undoToleratesTheMillisecondRoundingOfAReloadedLog() {
        let (handler, attendance) = make(latest: LocationAttendance(lastClockIn: when.addingTimeInterval(0.0004)))
        handler.handle(actionIdentifier: ClockNotificationIdentifiers.undoAction, payload: payload(.clockIn))
        #expect(attendance.undoneLocationIds == ["office"])
    }

    @Test func undoOfAClockOutMatchesTheLatestClockOut() {
        let (handler, attendance) = make(latest: LocationAttendance(lastClockIn: when.addingTimeInterval(-3600), lastClockOut: when))
        handler.handle(actionIdentifier: ClockNotificationIdentifiers.undoAction, payload: payload(.clockOut))
        #expect(attendance.undoneLocationIds == ["office"])
    }

    @Test func confirmForAWorksiteThatNoLongerExistsIsANoOp() {
        let (handler, attendance) = make(registered: ["depot"])
        handler.handle(actionIdentifier: ClockNotificationIdentifiers.confirmAction, payload: payload(.clockIn))
        handler.handle(actionIdentifier: ClockNotificationIdentifiers.confirmAction, payload: payload(.clockOut))
        #expect(attendance.recordedClockIns.isEmpty)
        #expect(attendance.recordedClockOuts.isEmpty)
    }

    @Test func confirmRecordsAClockInAtTheTapTimeWithSourceAuto() {
        let (handler, attendance) = make()
        handler.handle(actionIdentifier: ClockNotificationIdentifiers.confirmAction, payload: payload(.clockIn))
        #expect(attendance.recordedClockIns == [.init(locationId: "office", source: .auto, date: tap)])
        #expect(attendance.recordedClockOuts.isEmpty)
    }

    @Test func confirmRecordsAClockOut() {
        let (handler, attendance) = make()
        handler.handle(actionIdentifier: ClockNotificationIdentifiers.confirmAction, payload: payload(.clockOut))
        #expect(attendance.recordedClockOuts == [.init(locationId: "office", source: .auto, date: tap)])
    }

    @Test(arguments: [
        ClockNotificationIdentifiers.dismissAction,
        UNNotificationDismissActionIdentifier,
        UNNotificationDefaultActionIdentifier,
        "something.else",
    ])
    func dismissTheDefaultTapAndUnknownActionsDoNothing(action: String) {
        let (handler, attendance) = make()
        handler.handle(actionIdentifier: action, payload: payload(.clockIn))
        #expect(attendance.undoneLocationIds.isEmpty)
        #expect(attendance.recordedClockIns.isEmpty)
        #expect(attendance.recordedClockOuts.isEmpty)
    }

    @Test func aMalformedPayloadIsANoOp() {
        let (handler, attendance) = make()
        handler.handle(actionIdentifier: ClockNotificationIdentifiers.undoAction, payload: nil)
        handler.handle(actionIdentifier: ClockNotificationIdentifiers.confirmAction, payload: nil)
        #expect(attendance.undoneLocationIds.isEmpty)
        #expect(attendance.recordedClockIns.isEmpty)
    }

    // MARK: Payload

    @Test func aPayloadRoundTripsThroughUserInfo() {
        let original = payload(.clockOut)
        #expect(ClockNotificationPayload(userInfo: original.userInfo) == original)
    }

    @Test func aPayloadWithAnyBadFieldIsRejected() {
        let good = payload(.clockIn).userInfo
        #expect(ClockNotificationPayload(userInfo: [:]) == nil)
        for key in good.keys {
            var missing = good
            missing[key] = nil
            #expect(ClockNotificationPayload(userInfo: missing) == nil)
        }
        var blank = good
        blank["clock.locationId"] = "  "
        var badType = good
        badType["clock.type"] = "nap"
        var badSource = good
        badSource["clock.source"] = "robot"
        var nan = good
        nan["clock.timestamp"] = Double.nan
        var wrongKind = good
        wrongKind["clock.timestamp"] = "yesterday"
        for bad in [blank, badType, badSource, nan, wrongKind] {
            #expect(ClockNotificationPayload(userInfo: bad) == nil)
        }
    }

    // MARK: Categories and content

    @Test func theCategoriesCarryTheRightActions() throws {
        let categories = Dictionary(uniqueKeysWithValues: ClockNotificationCatalog.categories().map { ($0.identifier, $0) })
        #expect(Set(categories.keys) == [
            ClockNotificationIdentifiers.undoCategory,
            ClockNotificationIdentifiers.confirmCategory,
            ClockNotificationIdentifiers.recordedCategory,
        ])
        #expect(try #require(categories[ClockNotificationIdentifiers.undoCategory]).actions.map(\.identifier) == [ClockNotificationIdentifiers.undoAction])
        #expect(try #require(categories[ClockNotificationIdentifiers.confirmCategory]).actions.map(\.identifier)
            == [ClockNotificationIdentifiers.confirmAction, ClockNotificationIdentifiers.dismissAction])
        #expect(try #require(categories[ClockNotificationIdentifiers.recordedCategory]).actions.isEmpty)

        // Undo and Confirm need the device unlocked; Dismiss does not.
        let actions = categories.values.flatMap(\.actions)
        for action in actions {
            let needsUnlock = action.identifier != ClockNotificationIdentifiers.dismissAction
            #expect(action.options.contains(.authenticationRequired) == needsUnlock)
        }
        // Every category hides the worksite name when previews are hidden.
        for category in categories.values {
            #expect(category.hiddenPreviewsBodyPlaceholder == ClockNotificationContent.hiddenPreviewPlaceholder)
            #expect(!category.hiddenPreviewsBodyPlaceholder.isEmpty)
        }
    }

    @Test func contentUsesTheKindsCategoryTitleAndPayload() {
        let undo = ClockNotificationRequest(kind: .recorded(withUndo: true), worksiteName: "HQ", payload: payload(.clockIn))
        let content = ClockNotificationCatalog.content(for: undo)
        #expect(content.categoryIdentifier == ClockNotificationIdentifiers.undoCategory)
        #expect(content.title.contains("HQ"))
        #expect(content.threadIdentifier == "office")
        #expect(ClockNotificationPayload(userInfo: content.userInfo) == payload(.clockIn))

        let confirm = ClockNotificationRequest(kind: .confirm, worksiteName: "HQ", payload: payload(.clockOut))
        #expect(ClockNotificationCatalog.content(for: confirm).categoryIdentifier == ClockNotificationIdentifiers.confirmCategory)
        let plain = ClockNotificationRequest(kind: .recorded(withUndo: false), worksiteName: "HQ", payload: payload(.clockOut))
        #expect(ClockNotificationCatalog.content(for: plain).categoryIdentifier == ClockNotificationIdentifiers.recordedCategory)
    }

    @Test func eachKindAndTypeHasADistinctTitle() {
        var titles: Set<String> = []
        for kind in [ClockNotificationRequest.Kind.recorded(withUndo: true), .confirm] {
            for type in [ClockType.clockIn, .clockOut] {
                titles.insert(ClockNotificationContent.title(for: .init(kind: kind, worksiteName: "HQ", payload: payload(type))))
            }
        }
        #expect(titles.count == 4)
    }

    @Test func requestIdentifiersAreStablePerWorksiteAndType() {
        #expect(ClockNotificationIdentifiers.requestIdentifier(locationId: "a", type: .clockIn) == "clock.clockIn.a")
        #expect(ClockNotificationIdentifiers.requestIdentifier(locationId: "a", type: .clockOut) == "clock.clockOut.a")
    }

    @Test func onlyAnAuthorizedStatusCanPost() {
        #expect(ClockNotificationCatalog.canPost(.authorized))
        #expect(ClockNotificationCatalog.canPost(.provisional))
        #expect(!ClockNotificationCatalog.canPost(.denied))
        #expect(!ClockNotificationCatalog.canPost(.notDetermined))
    }
}
