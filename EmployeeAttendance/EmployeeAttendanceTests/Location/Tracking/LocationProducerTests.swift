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
}
