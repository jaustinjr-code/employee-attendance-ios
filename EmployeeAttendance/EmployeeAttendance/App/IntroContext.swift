import Foundation
import UIKit

extension IntroPolicy.Context {
    /// The context for this process: the launch arguments, Reduce Motion, and VoiceOver. Hosted unit
    /// tests count as testing, so they never play the intro either.
    @MainActor
    static func current(
        permissionPromptDue: Bool,
        arguments: [String] = ProcessInfo.processInfo.arguments,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> IntroPolicy.Context {
        IntroPolicy.Context(
            isTesting: arguments.contains("-uiTesting") || environment["XCTestConfigurationFilePath"] != nil,
            testingIntroRequested: arguments.contains("-uiTestingIntro"),
            reduceMotion: UIAccessibility.isReduceMotionEnabled,
            voiceOverRunning: UIAccessibility.isVoiceOverRunning,
            sceneIsActive: true, // A scene exists, or this view would not have been built.
            permissionPromptDue: permissionPromptDue
        )
    }
}
