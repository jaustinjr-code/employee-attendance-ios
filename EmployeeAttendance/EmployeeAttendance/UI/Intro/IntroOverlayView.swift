import SwiftUI

/// The launch intro (brand storyboard steps 2 to 6), drawn over the first screen. It draws whatever
/// `IntroPolicy.frame(at:plan:)` says for the time since it appeared, so it holds no animation state.
///
/// It is decoration: hidden from VoiceOver. It covers the screen and takes its touches for as long as it
/// plays (at most 1.7 s), but a tap on it skips it at once. It touches nothing else. It is built only
/// inside a scene, so a background relaunch with no UI never creates it.
struct IntroOverlayView: View {
    let plan: IntroPolicy.Plan
    /// Expose the overlay to the accessibility tree (UI tests only). In the app it is hidden.
    let exposedForTesting: Bool
    let onFinish: () -> Void

    /// Draw this one frame and never finish. For previews, which have no clock.
    var fixedFrame: IntroPolicy.Frame?

    /// How long `-uiTestingIntro` keeps the overlay before it removes itself.
    static let testingHoldSeconds = 5.0

    @State private var start = Date()

    var body: some View {
        TimelineView(.animation) { context in
            let elapsed = context.date.timeIntervalSince(start)
            // Under `-uiTestingIntro` the finished mark is held, so a UI test (which attaches after the
            // launch settles, well past 1.7 s) can find the overlay. A tap still skips it.
            let time = exposedForTesting ? min(elapsed, IntroPolicy.wordmarkEnd) : elapsed
            let frame = fixedFrame ?? IntroPolicy.frame(at: time, plan: plan)
            content(frame)
                .opacity(frame.overlayOpacity)
        }
        .background(Theme.Palette.brandSky)
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture(perform: onFinish) // Tap to skip.
        .task {
            guard fixedFrame == nil else { return }
            try? await Task.sleep(for: .seconds(exposedForTesting ? Self.testingHoldSeconds : IntroPolicy.duration(of: plan)))
            onFinish()
        }
        // One element, so a UI test can find it (decorative shapes have none of their own).
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(!exposedForTesting)
        .accessibilityIdentifier(AccessibilityID.Intro.overlay)
    }

    private func content(_ frame: IntroPolicy.Frame) -> some View {
        GeometryReader { proxy in
            let markHeight = min(proxy.size.width * 0.78, proxy.size.height * 0.4) * (780 / 840)
            let markWidth = markHeight * (840 / 780)
            VStack(spacing: Theme.Spacing.large) {
                mark(frame, width: markWidth, height: markHeight)
                wordmark(frame)
                    .opacity(frame.wordmarkOpacity)
                    .offset(y: frame.wordmarkOffset * markHeight)
            }
            .offset(y: frame.markLift * markHeight)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    /// The four layers share one frame, so each lines up with the others, and each transform pivots on
    /// the shape's own center (the badge and the hand turn about the clock's center, 724, 683).
    private func mark(_ frame: IntroPolicy.Frame, width: Double, height: Double) -> some View {
        let clockCenter = UnitPoint(x: (724 - 110) / 840, y: (683 - 130) / 780)
        return ZStack {
            Image("IntroHead")
                .resizable()
                .offset(y: frame.headOffset * height)
                .opacity(frame.personOpacity)
            Image("IntroShoulders")
                .resizable()
                .offset(y: frame.shouldersOffset * height)
                .opacity(frame.personOpacity)
            Image("IntroBadge")
                .resizable()
                .scaleEffect(frame.badgeScale, anchor: clockCenter)
                .opacity(frame.badgeOpacity)
            Image("IntroHand")
                .resizable()
                .rotationEffect(.degrees(frame.handRotation), anchor: clockCenter)
                .scaleEffect(frame.badgeScale, anchor: clockCenter)
                .opacity(frame.badgeOpacity)
        }
        .frame(width: width, height: height)
    }

    /// PLACEHOLDER wordmark: the pack has no font file or vector wordmark, so this is system type. Replace
    /// with the designer's artwork (see design/brand/README.md, missing assets).
    private func wordmark(_ frame: IntroPolicy.Frame) -> some View {
        VStack(spacing: 0) {
            Text(LocalizedStringResource("intro.wordmark.overline"))
                .font(Theme.Typography.wordmarkOverline)
                .tracking(3)
                .foregroundStyle(Theme.Palette.introInk)
            Text(LocalizedStringResource("intro.wordmark.title"))
                .font(Theme.Typography.wordmarkTitle)
                .foregroundStyle(Theme.Palette.introTitle)
        }
    }
}

#if DEBUG
private let finishedFrame = IntroPolicy.frame(at: IntroPolicy.wordmarkEnd, plan: .full)

#Preview("Light") {
    IntroOverlayView(plan: .full, exposedForTesting: true, onFinish: {}, fixedFrame: finishedFrame)
}

#Preview("Dark") {
    IntroOverlayView(plan: .full, exposedForTesting: true, onFinish: {}, fixedFrame: finishedFrame)
        .preferredColorScheme(.dark)
}
#endif
