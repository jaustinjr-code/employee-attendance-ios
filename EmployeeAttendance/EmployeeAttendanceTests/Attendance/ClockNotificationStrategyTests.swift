import Testing
@testable import EmployeeAttendance

struct ClockNotificationStrategyTests {
    @Test func silentRecordsAndSaysNothing() {
        let strategy = ClockNotificationStrategy.forPreference(.silent)
        #expect(strategy.recordsImmediately)
        #expect(strategy.notification == nil)
    }

    @Test func notifyUndoRecordsThenPostsWithUndo() {
        let strategy = ClockNotificationStrategy.forPreference(.notifyUndo)
        #expect(strategy.recordsImmediately)
        #expect(strategy.notification == .recorded(withUndo: true))
    }

    @Test func confirmRecordsNothingAndAsks() {
        let strategy = ClockNotificationStrategy.forPreference(.confirm)
        #expect(!strategy.recordsImmediately)
        #expect(strategy.notification == .confirm)
    }

    @Test func theDefaultPreferenceIsNotifyUndo() {
        #expect(ClockNotificationPreference.default == .notifyUndo)
    }

    @Test func everyPreferenceHasAStrategy() {
        for preference in ClockNotificationPreference.allCases {
            _ = ClockNotificationStrategy.forPreference(preference)
        }
        #expect(ClockNotificationPreference.allCases.count == 3)
    }
}
