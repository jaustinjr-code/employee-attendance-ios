import Testing
@testable import EmployeeAttendance

struct RegionRegistrationPlanTests {
    private func target(id: String = "office", radius: Double = 100) throws -> GeofenceTarget {
        try GeofenceTarget(id: id, latitude: 37, longitude: -122, radiusMeters: radius)
    }

    private func existing(_ id: String, radius: Double = 100) -> RegionRegistrationPlan.Existing {
        .init(id: id, latitude: 37, longitude: -122, radiusMeters: radius)
    }

    @Test func anUnchangedTargetIsNotReRegistered() throws {
        let plan = RegionRegistrationPlan.plan(existing: [existing("office")], target: try target())
        #expect(plan.add == false)
        #expect(plan.remove.isEmpty)
    }

    @Test func nothingMonitoredAddsTheTarget() throws {
        let plan = RegionRegistrationPlan.plan(existing: [], target: try target())
        #expect(plan == RegionRegistrationPlan(remove: [], add: true))
    }

    @Test func otherIdentifiersAreRemovedAndTheUnchangedTargetIsKept() throws {
        let plan = RegionRegistrationPlan.plan(existing: [existing("old"), existing("office")], target: try target())
        #expect(plan == RegionRegistrationPlan(remove: ["old"], add: false))
    }

    @Test func aChangedRadiusReplacesTheCondition() throws {
        let plan = RegionRegistrationPlan.plan(existing: [existing("office", radius: 50)], target: try target())
        #expect(plan == RegionRegistrationPlan(remove: ["office"], add: true))
    }

    @Test func aConditionWeCannotReadIsNeverEqualAndIsReplaced() throws {
        let unreadable = RegionRegistrationPlan.Existing(id: "office", latitude: .nan, longitude: .nan, radiusMeters: .nan)
        let plan = RegionRegistrationPlan.plan(existing: [unreadable], target: try target())
        #expect(plan == RegionRegistrationPlan(remove: ["office"], add: true))
    }
}
