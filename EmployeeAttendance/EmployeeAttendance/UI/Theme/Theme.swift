import SwiftUI

/// Design tokens. Every color, font, and spacing value used by a view comes from here, so the brand
/// swap (assets are pending) touches this folder only. Until then: system semantic colors and
/// Dynamic Type text styles, which adapt to light and dark appearance and to the user's text size.
enum Theme {
    enum Spacing {
        static let small: CGFloat = 8
        static let medium: CGFloat = 16
        static let large: CGFloat = 20
        static let tiny: CGFloat = 4
    }

    enum Radius {
        static let card: CGFloat = 16
    }

    enum Size {
        /// Minimum tap target, per the Human Interface Guidelines.
        static let minTapTarget: CGFloat = 44
        /// Height of the worksite map preview on the detail screen.
        static let mapHeight: CGFloat = 220
    }

    enum Palette {
        static let background = Color(.systemGroupedBackground)
        static let card = Color(.secondarySystemGroupedBackground)
        static let primaryText = Color.primary
        /// Secondary text at >= 4.5:1 on the grouped background and the card, in both appearances
        /// (the system `.secondary` is about 3.3:1 in light mode).
        static let secondaryText = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.682, green: 0.682, blue: 0.698, alpha: 1)
                : UIColor(red: 0.333, green: 0.333, blue: 0.353, alpha: 1)
        })
        /// Defined in the asset catalog (`AccentColor`), >= 4.5:1 against `onAccent` in both appearances.
        static let accent = Color.accentColor
        static let onAccent = Color.white
        /// Accent-colored TEXT on the grouped background or a bordered/tinted fill. The raw accent is
        /// about 3.0:1 in dark mode, so text uses this instead. Light (11, 87, 208): 5.7:1 on the
        /// grouped background, 4.6:1 on a 15% accent fill, 6.4:1 on white. Dark (100, 170, 255): 7.1:1
        /// on #1C1C1E, 5.4:1 on a 15% accent fill.
        static let accentText = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 100 / 255, green: 170 / 255, blue: 1, alpha: 1)
                : UIColor(red: 11 / 255, green: 87 / 255, blue: 208 / 255, alpha: 1)
        })
        /// Error TEXT at >= 4.5:1 on the grouped background and the card, in both appearances (the
        /// system red is about 3.6:1 on white). Light (179, 38, 30): 5.9:1 on the grouped background.
        /// Dark (255, 140, 130): 7.6:1 on the card.
        static let errorText = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 1, green: 140 / 255, blue: 130 / 255, alpha: 1)
                : UIColor(red: 179 / 255, green: 38 / 255, blue: 30 / 255, alpha: 1)
        })
    }

    enum Typography {
        static let date = Font.subheadline
        static let greeting = Font.largeTitle.bold()
        static let cardCaption = Font.subheadline
        static let clock = Font.system(.largeTitle, design: .rounded).bold().monospacedDigit()
        static let status = Font.body
        static let button = Font.headline
        static let chip = Font.subheadline.weight(.medium)
        static let dialogTitle = Font.title2.bold()
        static let dialogBody = Font.body
        static let dialogIcon = Font.largeTitle
        static let screenTitle = Font.title2.bold()
        static let rowTitle = Font.headline
        static let body = Font.body
        static let caption = Font.footnote
        static let pillName = Font.subheadline.weight(.semibold)
        static let pillDetail = Font.caption
    }
}
