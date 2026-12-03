import Testing
@testable import EmployeeAttendance

struct LocationPowerPolicyTests {
    @Test func unknownAcquiresQuicklyAndAccurately() {
        #expect(LocationPowerPolicy.foregroundConfig(proximity: .unknown).priority == .highAccuracy)
    }

    @Test func insideIsBalanced() {
        #expect(LocationPowerPolicy.foregroundConfig(proximity: .inside).priority == .balanced)
    }

    @Test func outsideIsLowPower() {
        #expect(LocationPowerPolicy.foregroundConfig(proximity: .outside).priority == .lowPower)
    }

    @Test func awayPollsLessOftenThanPresentAndPresentLessOftenThanAcquiring() {
        let unknown = LocationPowerPolicy.foregroundConfig(proximity: .unknown).minimumIntervalSeconds
        let inside = LocationPowerPolicy.foregroundConfig(proximity: .inside).minimumIntervalSeconds
        let outside = LocationPowerPolicy.foregroundConfig(proximity: .outside).minimumIntervalSeconds
        #expect(unknown < inside)
        #expect(inside < outside)
    }
}
