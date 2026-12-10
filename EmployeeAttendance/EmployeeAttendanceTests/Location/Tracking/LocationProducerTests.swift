import Testing
@testable import EmployeeAttendance

struct LocationProducerTests {
    @Test(arguments: [
        (LocationAccessLevel.always, true, LocationProducer.background),
        (.always, false, .none),
        (.whenInUse, true, .foreground),
        (.whenInUse, false, .none),
        (.none, true, .none),
        (.none, false, .none),
    ])
    func selectsExactlyOneProducer(access: LocationAccessLevel, worksite: Bool, expected: LocationProducer) {
        #expect(LocationProducer.select(access: access, hasActiveWorksite: worksite) == expected)
    }

    @Test(arguments: [
        (LocationProducer.foreground, true, true), (.foreground, false, false),
        (.background, true, true), (.background, false, false),
        (.none, true, false), (.none, false, false),
    ])
    func theForegroundCollectorRunsOnlyWhileASceneIsActive(producer: LocationProducer, sceneIsActive: Bool, expected: Bool) {
        #expect(producer.shouldRunForegroundCollector(sceneIsActive: sceneIsActive) == expected)
    }
}
