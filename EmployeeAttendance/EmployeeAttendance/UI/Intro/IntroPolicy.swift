import Foundation

/// When the launch intro plays, and what each frame of it looks like. Pure: no UIKit, no SwiftUI, no
/// clock, so the timing and the Reduce Motion rule are unit-tested and the view only draws a frame.
///
/// The motion is the brand storyboard (`design/brand/source/splash_motion_storyboard.png`), steps 2 to 6;
/// step 1 is the static launch screen. Total 1.7 s.
nonisolated enum IntroPolicy {
    /// What to do on the first scene appearance.
    enum Plan: Equatable {
        /// Show nothing.
        case skip
        /// Reduce Motion: the finished mark fades in and out, with no movement.
        case crossFade
        /// The full storyboard.
        case full
    }

    /// The facts the decision needs, read from the process by the app shell.
    struct Context: Equatable {
        /// `-uiTesting` or a hosted unit test run.
        var isTesting = false
        /// `-uiTestingIntro`: play the intro even while testing.
        var testingIntroRequested = false
        var reduceMotion = false
        /// VoiceOver users do not see the animation, and a wait before the screen reads is only cost.
        var voiceOverRunning = false
        /// A scene exists and is in the foreground. A background relaunch for a region event has none, and
        /// then no view is ever built, so this is a second guard rather than the only one.
        var sceneIsActive = true
        /// A location permission rationale will present at launch. The intro would play under it, and the
        /// user has to act on it, so the intro stands down.
        var permissionPromptDue = false
    }

    static func plan(_ context: Context) -> Plan {
        guard context.sceneIsActive, !context.voiceOverRunning, !context.permissionPromptDue else { return .skip }
        if context.isTesting, !context.testingIntroRequested { return .skip }
        return context.reduceMotion ? .crossFade : .full
    }

    // MARK: Timing (seconds, from the storyboard)

    static let personEnd = 0.25
    static let badgeEnd = 0.55
    static let handsEnd = 0.95
    static let wordmarkEnd = 1.30
    /// Hold until here, then fade out.
    static let fadeStart = 1.50
    /// Total length of the full intro. Never more than 1.7 s.
    static let fullDuration = 1.7
    /// Total length of the Reduce Motion cross-fade.
    static let crossFadeDuration = 0.6

    static func duration(of plan: Plan) -> Double {
        switch plan {
        case .skip: 0
        case .crossFade: crossFadeDuration
        case .full: fullDuration
        }
    }

    /// Everything the view draws at one instant. Offsets are fractions of the mark's height.
    struct Frame: Equatable {
        /// Head: drops in from above (negative offset, easing to 0).
        var headOffset = 0.0
        /// Shoulders: rise from below (positive offset, easing to 0).
        var shouldersOffset = 0.0
        var personOpacity = 0.0
        var badgeScale = 0.0
        var badgeOpacity = 0.0
        /// The 3 o'clock hand, in degrees. -90 is stacked on 12, 0 is pointing at 3.
        var handRotation = -90.0
        /// The whole mark lifts by this fraction of its height (negative is up).
        var markLift = 0.0
        var wordmarkOpacity = 0.0
        /// The wordmark rises from this fraction below its rest position, to 0.
        var wordmarkOffset = 0.0
        var overlayOpacity = 1.0
    }

    /// The frame `elapsed` seconds into a plan. Clamped, so any time is safe.
    static func frame(at elapsed: Double, plan: Plan) -> Frame {
        switch plan {
        case .skip:
            return Frame(overlayOpacity: 0)
        case .crossFade:
            return crossFadeFrame(at: elapsed)
        case .full:
            return fullFrame(at: elapsed)
        }
    }

    private static func fullFrame(at t: Double) -> Frame {
        var f = Frame()
        // Person assembles, decelerating, fading in.
        let person = decelerate(progress(t, 0, personEnd))
        f.headOffset = -0.18 * (1 - person)
        f.shouldersOffset = 0.18 * (1 - person)
        f.personOpacity = person
        // Badge pops: scale 0.3 to 1.1 to 1.0 (overshoot), over 300 ms.
        let badge = progress(t, personEnd, badgeEnd)
        if badge > 0 {
            f.badgeScale = badge < 0.6
                ? 0.3 + (1.1 - 0.3) * decelerate(badge / 0.6)
                : 1.1 - 0.1 * easeInOut((badge - 0.6) / 0.4)
            f.badgeOpacity = min(1, badge * 4)
        }
        // Hands sweep: the 3 o'clock hand rotates a quarter turn clockwise.
        f.handRotation = -90 + 90 * easeInOut(progress(t, badgeEnd, handsEnd))
        // Lift and wordmark.
        let lift = decelerate(progress(t, handsEnd, wordmarkEnd))
        f.markLift = -0.10 * lift
        f.wordmarkOpacity = lift
        f.wordmarkOffset = 0.12 * (1 - lift)
        // Hand-off: hold, then fade out.
        f.overlayOpacity = 1 - progress(t, fadeStart, fullDuration)
        return f
    }

    /// The finished mark, fading in over the first third and out over the last third.
    private static func crossFadeFrame(at t: Double) -> Frame {
        let third = crossFadeDuration / 3
        let opacity = min(progress(t, 0, third), 1 - progress(t, crossFadeDuration - third, crossFadeDuration))
        return Frame(
            personOpacity: 1, badgeScale: 1, badgeOpacity: 1, handRotation: 0,
            markLift: -0.10, wordmarkOpacity: 1, overlayOpacity: opacity
        )
    }

    // MARK: Easing

    /// 0 before `start`, 1 after `end`, linear between.
    static func progress(_ t: Double, _ start: Double, _ end: Double) -> Double {
        guard end > start else { return t >= end ? 1 : 0 }
        return min(1, max(0, (t - start) / (end - start)))
    }

    static func decelerate(_ x: Double) -> Double { 1 - (1 - x) * (1 - x) * (1 - x) }

    static func easeInOut(_ x: Double) -> Double { x < 0.5 ? 2 * x * x : 1 - pow(-2 * x + 2, 2) / 2 }
}
