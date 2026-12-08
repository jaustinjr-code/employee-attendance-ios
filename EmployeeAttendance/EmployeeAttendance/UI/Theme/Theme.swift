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
        /// Increase Contrast: light #3A3A3C (about 10:1), dark #D1D1D6 (about 12:1).
        static let secondaryText = Color(UIColor { traits in
            let high = traits.accessibilityContrast == .high
            return traits.userInterfaceStyle == .dark
                ? (high ? UIColor(red: 0.820, green: 0.820, blue: 0.839, alpha: 1) : UIColor(red: 0.682, green: 0.682, blue: 0.698, alpha: 1))
                : (high ? UIColor(red: 0.227, green: 0.227, blue: 0.235, alpha: 1) : UIColor(red: 0.333, green: 0.333, blue: 0.353, alpha: 1))
        })
        // Brand colors (asset catalog). Contrast, WCAG 2.2 ratios computed from the sRGB values:
        //
        //   Backgrounds: grouped light #F2F2F7, card light #FFFFFF, grouped dark #000000, card dark #1C1C1E.
        //   Text           | light on grouped / card | dark on grouped / card
        //   primaryText    | 18.8 / 21.0             | 21.0 / 17.0
        //   secondaryText  | 6.7 / 7.4               | 9.5 / 7.7
        //   accentText     | 6.1 / 6.8 (deep)        | 13.2 / 10.7 (sky)
        //   errorText      | 5.9 / 6.5               | 9.3 / 7.6
        //   Text on a 15% accent tint (bordered buttons): light 4.9 grouped / 5.4 card, dark 10.4 / 7.6.
        //   onAccent on accent (prominent buttons): light white on deep 6.8, dark #0F2438 on sky 9.9.
        //   Wordmark: ink #1B2A38 on sky #A9D2F2 9.2 (light), sky on #1B2A38 9.2 (dark). Deep on sky is
        //   only 4.3, so it is for LARGE text (needs 3.0) and shapes, never for small text.
        //   Apricot (`BrandApricot`, the clock face) is a fill only and is never used for text (deep on apricot
        //   is 4.7). The `BrandDeep` and `BrandApricot` sets are used by the intro and launch artwork only.

        /// The sky and the launch/intro background. Light #A9D2F2, dark #1B2A38 (a navy, so the launch
        /// screen does not flash bright in dark mode).
        static let brandSky = Color("BrandSky")
        /// `AccentColor` in the asset catalog: deep #2E5E8C in light, a lighter sky #A9D2F2 in dark so it
        /// keeps >= 4.5:1 on the dark card. Increase Contrast: #1D3F5E (light), #D2E8FA (dark). Fills for
        /// prominent buttons, with `onAccent` on top.
        static let accent = Color.accentColor
        /// Text on an `accent` fill: white on deep (light), #0F2438 on sky (dark).
        static let onAccent = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 15 / 255, green: 36 / 255, blue: 56 / 255, alpha: 1)
                : UIColor.white
        })
        /// Accent-colored TEXT and icons on the grouped background, a card, or a 15% accent tint. The same
        /// values as `accent` now that both pass 4.5:1 on every surface, kept as its own token so a
        /// future brand change can split them. (The old light value, 5.7:1 on the grouped background and
        /// 4.6:1 on a tint, is replaced by deep at 6.1:1 and 4.9:1: it did change, upward.)
        static let accentText = accent
        /// The wordmark title: deep in light (4.3:1 on sky, large bold text only), sky on navy in dark (9.2:1).
        static let introTitle = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 169 / 255, green: 210 / 255, blue: 242 / 255, alpha: 1)
                : UIColor(red: 46 / 255, green: 94 / 255, blue: 140 / 255, alpha: 1)
        })
        /// Wordmark and intro ink: #1B2A38 on sky in light (9.2:1), sky on navy in dark (9.2:1).
        static let introInk = Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 169 / 255, green: 210 / 255, blue: 242 / 255, alpha: 1)
                : UIColor(red: 27 / 255, green: 42 / 255, blue: 56 / 255, alpha: 1)
        })
        /// Error TEXT at >= 4.5:1 on the grouped background and the card, in both appearances (the
        /// system red is about 3.6:1 on white). Light (179, 38, 30), dark (255, 140, 130).
        /// Increase Contrast: light (140, 26, 18), dark (255, 180, 171).
        static let errorText = Color(UIColor { traits in
            let high = traits.accessibilityContrast == .high
            return traits.userInterfaceStyle == .dark
                ? (high ? UIColor(red: 1, green: 180 / 255, blue: 171 / 255, alpha: 1) : UIColor(red: 1, green: 140 / 255, blue: 130 / 255, alpha: 1))
                : (high ? UIColor(red: 140 / 255, green: 26 / 255, blue: 18 / 255, alpha: 1) : UIColor(red: 179 / 255, green: 38 / 255, blue: 30 / 255, alpha: 1))
        })
    }

    enum Typography {
        static let date = Font.subheadline
        static let greeting = Font.largeTitle.bold()
        static let cardCaption = Font.subheadline
        /// The clock at accessibility sizes: `.title` still scales with the user's setting but fits the card.
        static let clockAccessible = Font.system(.title, design: .rounded).bold().monospacedDigit()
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
        static let legalTitle = Font.title2.bold()
        static let legalSection = Font.title3.weight(.semibold)
        static let legalSubsection = Font.headline
        static let pillName = Font.subheadline.weight(.semibold)
        static let pillDetail = Font.caption
        /// "Attendance" in the wordmark. Large and bold, so deep on sky (4.3:1) passes the 3.0:1 large-text bar.
        static let wordmarkTitle = Font.system(.largeTitle, design: .rounded).bold()
        static let wordmarkOverline = Font.system(.footnote, design: .rounded).weight(.medium)
    }
}
