import Testing
@testable import EmployeeAttendance

struct IntroPolicyTests {
    private func plan(
        testing: Bool = false, introRequested: Bool = false, reduceMotion: Bool = false,
        voiceOver: Bool = false, sceneActive: Bool = true, promptDue: Bool = false
    ) -> IntroPolicy.Plan {
        IntroPolicy.plan(.init(
            isTesting: testing, testingIntroRequested: introRequested, reduceMotion: reduceMotion,
            voiceOverRunning: voiceOver, sceneIsActive: sceneActive, permissionPromptDue: promptDue
        ))
    }

    // MARK: when

    @Test func playsInFullByDefault() {
        #expect(plan() == .full)
    }

    @Test func isSkippedWhileTestingUnlessRequested() {
        #expect(plan(testing: true) == .skip)
        #expect(plan(testing: true, introRequested: true) == .full)
    }

    @Test func reduceMotionGetsTheCrossFadeNotTheMovement() {
        #expect(plan(reduceMotion: true) == .crossFade)
        #expect(plan(testing: true, introRequested: true, reduceMotion: true) == .crossFade)
    }

    @Test func voiceOverAndAnInactiveSceneSkipIt() {
        #expect(plan(voiceOver: true) == .skip)
        #expect(plan(sceneActive: false) == .skip)
    }

    @Test func aPermissionPromptDueAtLaunchSkipsIt() {
        #expect(plan(promptDue: true) == .skip)
        #expect(plan(testing: true, introRequested: true, promptDue: true) == .skip)
    }

    @Test func aTestRunThatDidNotAskNeverPlaysEvenWithReduceMotion() {
        #expect(plan(testing: true, reduceMotion: true) == .skip)
    }

    // MARK: how long

    @Test func theIntroNeverExceedsOnePointSevenSeconds() {
        #expect(IntroPolicy.duration(of: .full) <= 1.7)
        #expect(IntroPolicy.duration(of: .crossFade) <= 1.7)
        #expect(IntroPolicy.duration(of: .skip) == 0)
    }

    @Test func theStepsAreInOrderAndEndInsideTheTotal() {
        let ends = [IntroPolicy.personEnd, IntroPolicy.badgeEnd, IntroPolicy.handsEnd, IntroPolicy.wordmarkEnd, IntroPolicy.fadeStart, IntroPolicy.fullDuration]
        #expect(ends == ends.sorted())
        #expect(ends.last! <= 1.7)
    }

    // MARK: frames

    @Test func startsInvisible() {
        let f = IntroPolicy.frame(at: 0, plan: .full)
        #expect(f.personOpacity == 0)
        #expect(f.badgeOpacity == 0)
        #expect(f.wordmarkOpacity == 0)
        #expect(f.handRotation == -90)
        #expect(f.overlayOpacity == 1)
    }

    @Test func thePersonHasAssembledAtTwoFifty() {
        let f = IntroPolicy.frame(at: IntroPolicy.personEnd, plan: .full)
        #expect(f.personOpacity == 1)
        #expect(f.headOffset == 0)
        #expect(f.shouldersOffset == 0)
        let mid = IntroPolicy.frame(at: 0.1, plan: .full)
        #expect(mid.headOffset < 0) // From above.
        #expect(mid.shouldersOffset > 0) // From below.
    }

    @Test func theBadgeOvershootsToOnePointOneThenSettlesAtOne() {
        let start = IntroPolicy.personEnd, span = IntroPolicy.badgeEnd - IntroPolicy.personEnd
        #expect(abs(IntroPolicy.frame(at: start + 0.0001, plan: .full).badgeScale - 0.3) < 0.01)
        let peak = IntroPolicy.frame(at: start + span * 0.6, plan: .full).badgeScale
        #expect(abs(peak - 1.1) < 0.001)
        #expect(abs(IntroPolicy.frame(at: IntroPolicy.badgeEnd, plan: .full).badgeScale - 1.0) < 0.001)
    }

    @Test func theHandSweepsAQuarterTurnClockwise() {
        #expect(IntroPolicy.frame(at: IntroPolicy.badgeEnd, plan: .full).handRotation == -90)
        #expect(IntroPolicy.frame(at: IntroPolicy.handsEnd, plan: .full).handRotation == 0)
        let mid = IntroPolicy.frame(at: 0.75, plan: .full).handRotation
        #expect(mid > -90 && mid < 0)
    }

    @Test func theWordmarkRisesAndTheMarkLifts() {
        let done = IntroPolicy.frame(at: IntroPolicy.wordmarkEnd, plan: .full)
        #expect(done.wordmarkOpacity == 1)
        #expect(done.wordmarkOffset == 0)
        #expect(done.markLift < 0)
        #expect(IntroPolicy.frame(at: IntroPolicy.handsEnd, plan: .full).wordmarkOpacity == 0)
    }

    @Test func holdsThenFadesOutToNothing() {
        #expect(IntroPolicy.frame(at: IntroPolicy.fadeStart, plan: .full).overlayOpacity == 1)
        let mid = IntroPolicy.frame(at: 1.6, plan: .full).overlayOpacity
        #expect(mid > 0 && mid < 1)
        #expect(IntroPolicy.frame(at: IntroPolicy.fullDuration, plan: .full).overlayOpacity == 0)
    }

    @Test func framesAreClampedOutsideTheTimeline() {
        #expect(IntroPolicy.frame(at: -5, plan: .full) == IntroPolicy.frame(at: 0, plan: .full))
        #expect(IntroPolicy.frame(at: 99, plan: .full).overlayOpacity == 0)
    }

    @Test func theCrossFadeNeverMovesAnything() {
        for t in [0.0, 0.1, 0.3, 0.5, 0.6] {
            let f = IntroPolicy.frame(at: t, plan: .crossFade)
            #expect(f.headOffset == 0 && f.shouldersOffset == 0 && f.wordmarkOffset == 0)
            #expect(f.handRotation == 0 && f.badgeScale == 1)
        }
        #expect(IntroPolicy.frame(at: 0, plan: .crossFade).overlayOpacity == 0)
        #expect(IntroPolicy.frame(at: 0.3, plan: .crossFade).overlayOpacity == 1)
        #expect(IntroPolicy.frame(at: 0.6, plan: .crossFade).overlayOpacity == 0)
    }

    @Test func aSkippedPlanDrawsNothing() {
        #expect(IntroPolicy.frame(at: 0.5, plan: .skip).overlayOpacity == 0)
    }
}
