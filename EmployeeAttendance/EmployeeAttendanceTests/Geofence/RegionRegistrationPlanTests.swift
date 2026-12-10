import CoreLocation
import Testing
@testable import EmployeeAttendance

struct RegionRegistrationPlanTests {
    private func target(id: String = "office", radius: Double = 100) throws -> GeofenceTarget {
        try GeofenceTarget(id: id, latitude: 37, longitude: -122, radiusMeters: radius)
    }

    private func existing(
        _ id: String,
        latitude: Double = 37,
        longitude: Double = -122,
        radius: Double = 100,
        state: CLMonitor.Event.State = .unknown
    ) -> RegionRegistrationPlan.Existing {
        .init(id: id, latitude: latitude, longitude: longitude, radiusMeters: radius, state: state)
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

    @Test(arguments: [CLMonitor.Event.State.satisfied, .unsatisfied, .unknown])
    func aLiveRecordWithTheSameGeometryIsKept(state: CLMonitor.Event.State) throws {
        let plan = RegionRegistrationPlan.plan(existing: [existing("office", state: state)], target: try target())
        #expect(plan == RegionRegistrationPlan(remove: [], add: false))
    }

    @available(iOS 17.2, *)
    @Test func anUnmonitoredRecordWithTheSameGeometryIsReplaced() throws {
        let plan = RegionRegistrationPlan.plan(existing: [existing("office", state: .unmonitored)], target: try target())
        #expect(plan == RegionRegistrationPlan(remove: ["office"], add: true))
    }

    @Test func geometryWithinTheToleranceIsUnchanged() throws {
        let nudged = existing("office", latitude: 37 + 5e-8, longitude: -122 - 5e-8, radius: 100.005)
        let plan = RegionRegistrationPlan.plan(existing: [nudged], target: try target())
        #expect(plan == RegionRegistrationPlan(remove: [], add: false))
    }

    @Test func geometryBeyondTheToleranceIsReplaced() throws {
        for changed in [
            existing("office", latitude: 37 + 2e-7),
            existing("office", longitude: -122 + 2e-7),
            existing("office", radius: 100.02),
        ] {
            let plan = RegionRegistrationPlan.plan(existing: [changed], target: try target())
            #expect(plan == RegionRegistrationPlan(remove: ["office"], add: true))
        }
    }
}
