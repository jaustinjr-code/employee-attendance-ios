import Testing
@testable import EmployeeAttendance

@MainActor
struct CancellableLookupTests {
    /// A hand-written request: records the `finish` callback and whether it was cancelled.
    @MainActor private final class Request {
        var finish: (@MainActor (Result<Int, AddressLookupError>) -> Void)?
        private(set) var cancelCount = 0
        private(set) var startCount = 0

        func start(_ finish: @escaping @MainActor (Result<Int, AddressLookupError>) -> Void) -> @MainActor () -> Void {
            startCount += 1
            self.finish = finish
            return { [self] in cancelCount += 1 }
        }
    }

    private func run(_ request: Request) -> Task<Result<Int, AddressLookupError>, Never> {
        Task { @MainActor in
            do throws(AddressLookupError) {
                return .success(try await CancellableLookup.run { request.start($0) })
            } catch {
                return .failure(error)
            }
        }
    }

    @Test func successIsDeliveredOnce() async {
        let request = Request()
        let task = run(request)
        #expect(await settle { request.finish != nil })

        request.finish?(.success(7))
        request.finish?(.success(8)) // A duplicate callback is ignored.

        #expect(await task.value == .success(7))
        #expect(request.cancelCount == 0)
    }

    @Test func aFailureIsDelivered() async {
        let request = Request()
        let task = run(request)
        #expect(await settle { request.finish != nil })

        request.finish?(.failure(.network))

        #expect(await task.value == .failure(.network))
    }

    @Test func cancellingAPendingLookupThrowsCancelledAndCancelsTheRequest() async {
        let request = Request()
        let task = run(request)
        #expect(await settle { request.finish != nil })

        task.cancel()

        #expect(await task.value == .failure(.cancelled))
        #expect(request.cancelCount == 1)
    }

    @Test func aCallbackAfterCancelIsIgnored() async {
        let request = Request()
        let task = run(request)
        #expect(await settle { request.finish != nil })
        task.cancel()
        #expect(await task.value == .failure(.cancelled))

        request.finish?(.success(9)) // Late: must not resume twice or change the outcome.
        await quiesce()

        #expect(request.cancelCount == 1)
    }

    @Test func aTaskCancelledBeforeItStartsStillTerminatesAsCancelled() async {
        let request = Request()
        let task = run(request)
        task.cancel() // Before the task has had a chance to run.

        // Whichever order the cancel hop and the start take, the lookup ends and nothing hangs.
        await quiesce() // Lets the cancel hop and the start both run.
        request.finish?(.success(1)) // Too late: the cancel already won.
        #expect(await task.value == .failure(.cancelled))
    }
}
