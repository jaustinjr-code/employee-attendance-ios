# Brand, App Icon, Launch Screen, and Intro

The app carries the Employee Attendance brand in four places: the color tokens, the app icon, the
static launch screen, and a launch intro of at most 1.7 s that plays over the first screen. Brand
art comes only from the brand pack in `design/brand/`. Every in-app glyph is an SF Symbol. Where the
pack came from, and how each iOS file was derived from it, is in
[design/brand/README.md](../../design/brand/README.md).

Paths are relative to `EmployeeAttendance/EmployeeAttendance/` unless they start with `design/`.

---

## Files

| File | Role |
| --- | --- |
| `Assets.xcassets/BrandSky.colorset`, `BrandApricot.colorset`, `BrandDeep.colorset` | the brand palette |
| `Assets.xcassets/AccentColor.colorset` | the accent, with dark and Increase Contrast variants |
| `Assets.xcassets/AppIcon.appiconset` | `AppIcon-light.png`, `AppIcon-dark.png`, `AppIcon-tinted.png`, 1024 by 1024 |
| `Assets.xcassets/IntroHead.imageset`, `IntroShoulders.imageset`, `IntroBadge.imageset`, `IntroHand.imageset` | the mark cut into the four pieces the intro moves |
| `Info.plist` | `UILaunchScreen` |
| `UI/Theme/Theme.swift` | the color and type tokens, and the contrast table in a comment beside them |
| `UI/Intro/IntroPolicy.swift` | when the intro plays, and every frame of it. Pure |
| `UI/Intro/IntroOverlayView.swift` | draws a frame, skips on tap, removes itself when done |
| `App/IntroContext.swift` | `IntroPolicy.Context.current()`, which reads launch arguments, Reduce Motion, and VoiceOver |
| `App/RootView.swift` | decides the plan once in `init` and overlays the intro |
| `design/brand/` | the pack (`source/`), the iOS icon sources (`ios/`), and the provenance README |

---

## Palette and contrast

| Asset | Light | Dark | Increase Contrast | Used by |
| --- | --- | --- | --- | --- |
| `BrandSky` | `#A9D2F2` | `#1B2A38` (a navy, so the launch screen does not flash bright) | none | `Theme.Palette.brandSky`, the launch screen background (`UIColorName`), the intro background |
| `AccentColor` | `#2E5E8C` (deep) | `#A9D2F2` (sky) | light `#1D3F5E`, dark `#D2E8FA` | `Theme.Palette.accent` and `accentText` |
| `BrandDeep` | `#2E5E8C` | none | none | no Swift code. The SVG artwork carries the same value inline |
| `BrandApricot` | `#FFCF9E` | none | none | no Swift code. The clock face in the SVG artwork. A fill only, never text |

`Theme.swift` holds the ratios, computed with the WCAG 2.2 formula from the sRGB values. The text
tokens on the grouped background and the card:

| Token | Light (grouped / card) | Dark (grouped / card) |
| --- | --- | --- |
| `primaryText` | 18.8 / 21.0 | 21.0 / 17.0 |
| `secondaryText` | 6.7 / 7.4 | 9.5 / 7.7 |
| `accentText` | 6.1 / 6.8 | 13.2 / 10.7 |
| `errorText` | 5.9 / 6.5 | 9.3 / 7.6 |

Text on a 15% accent tint (bordered buttons) is 4.9 and 5.4 in light, 10.4 and 7.6 in dark.
`onAccent` on `accent` is white on deep in light (6.8) and `#0F2438` on sky in dark (9.9). Deep on
sky is only 4.3:1, so it is used only for large text and shapes: the wordmark title is large bold
type, which needs 3:1. `secondaryText` and `errorText` have Increase Contrast variants in code;
`accent` has them in the color set.

The ratios are computed, not measured on a rendered screen. Change a token and its row in the
`Theme.swift` comment together.

---

## App icon

| Variant | File | State |
| --- | --- | --- |
| Light | `AppIcon-light.png` | the pack's tile artwork, square and full-bleed, with no alpha channel (`sips -g hasAlpha` reports `no`), which the App Store requires |
| Dark | `AppIcon-dark.png` | derived for iOS: transparent background, person recolored sky. **Placeholder pending designer sign-off** |
| Tinted | `AppIcon-tinted.png` | derived for iOS: grayscale on transparent. **Placeholder pending designer sign-off** |

The SVG sources are `design/brand/ios/AppIcon-light.svg`, `AppIcon-dark.svg`, and
`AppIcon-tinted.svg`. To regenerate a PNG, rasterize the SVG at 1024 by 1024 as described in
[design/brand/README.md](../../design/brand/README.md#what-was-derived-for-ios-and-how).

---

## Launch screen

The launch screen is static and declared in `Info.plist`, not a storyboard:

| Key under `UILaunchScreen` | Value |
| --- | --- |
| `UIColorName` | `BrandSky` |

It is a flat sky background with no image, which is storyboard step 1 of the brand motion ("nothing
else is drawn yet"). The intro builds the mark from nothing over it. An earlier version drew the finished
mark on the launch screen at its raw 840 pt size: it was cropped, and the intro then animated over a
ghost of itself. Do not add a launch image back unless the intro starts from the same pixels.
Verified in the simulator by recording a launch; dark mode is unverified by automation.

---

## The launch intro

`RootView.init` asks `IntroPolicy.plan(_:)` once, when the first scene is built, and keeps the
result in `@State`. `IntroOverlayView` draws over the first screen and removes itself when the plan
finishes or on a tap.

| Context | Plan |
| --- | --- |
| no active scene | `skip` |
| VoiceOver running | `skip` |
| `-uiTesting` or a hosted unit test, without `-uiTestingIntro` | `skip` |
| Reduce Motion | `crossFade` |
| otherwise | `full` |

A permission rationale due at launch does not skip the intro. `RootView` passes `isHeld: introPlan != nil` to
`locationPermissionHost`, so the dialog stays back until the intro is gone and then shows. (An earlier rule
skipped the intro on every first launch, so a new user never saw it.)

The rules are checked in that order. `full` follows storyboard steps 2 to 6
(`design/brand/source/splash_motion_storyboard.png`):

| Time (s) | Step |
| --- | --- |
| 0 to 0.25 (`personEnd`) | head drops in and shoulders rise, fading in |
| 0.25 to 0.55 (`badgeEnd`) | the clock badge pops, scale 0.3 to 1.1 to 1.0 |
| 0.55 to 0.95 (`handsEnd`) | the 3 o'clock hand sweeps a quarter turn |
| 0.95 to 1.30 (`wordmarkEnd`) | the mark lifts and the wordmark rises in |
| 1.50 to 1.70 (`fadeStart` to `fullDuration`) | hold, then fade out |

`crossFade` shows the finished mark with no movement, fading in over the first third of 0.6 s
(`crossFadeDuration`) and out over the last third.

The overlay is decoration. It is hidden from VoiceOver, it is never built without a scene, so a
background relaunch never creates it, and a tap anywhere skips it. While it plays it covers the
screen and takes touches, for at most 1.7 s.

Under `-uiTestingIntro` the plan is decided as if not testing, the overlay holds the finished frame
for `IntroOverlayView.testingHoldSeconds` (5 s) so a UI test can find it, and it is exposed to
accessibility as `intro.overlay`. Pass it with `UITestSupport.launch(intro: true)`.

### The placeholder wordmark

The pack has no wordmark artwork or font. The intro draws "EMPLOYEE" (`intro.wordmark.overline`)
over "Attendance" (`intro.wordmark.title`) in the rounded system font, with
`Theme.Typography.wordmarkOverline` and `wordmarkTitle` and the `introInk` and `introTitle` colors.
Replace it when the designer supplies the wordmark.

---

## Iconography

In-app icons are SF Symbols available on iOS 17, through `Image(systemName:)` or
`Label(_:systemImage:)`. Brand imagery (the icon, the intro pieces) comes only from
`design/brand/`. The rule and its reason are in
[coding-guidelines.md](../coding-guidelines.md#views-and-previews).

---

## Testing

| Test | Covers |
| --- | --- |
| `EmployeeAttendanceTests/UI/IntroPolicyTests.swift` | the plan for each context, Reduce Motion never moving anything, the 1.7 s cap, step order, every key frame, clamping outside the timeline, a skipped plan drawing nothing |
| `EmployeeAttendanceUITests/IntroUITests.swift` | absent by default, playing under `-uiTestingIntro` and removing itself, a tap skipping it |

Not verified by automation: the icon on the home screen in light, dark, and tinted modes, the
launch screen on a device, the intro animation itself, the wordmark's appearance, and contrast on a
rendered screen. No screenshot tool is chosen
([testing.md](../playbooks/testing.md#open-decision-screenshot-tests)).

---

## Missing assets

<!-- TODO(developer): supply these from the designer before App Store submission. -->

| Asset | Needed from | Stand-in today |
| --- | --- | --- |
| Wordmark ("EMPLOYEE / Attendance") as vector art or a font file | designer | localized `Text` in the rounded system font |
| Final icon art, and sign-off on the dark and tinted icons | designer | `AppIcon-dark.png` and `AppIcon-tinted.png` derived from the pack |
| App Store screenshots and marketing artwork | developer and designer | none ([app-store-readiness.md](../playbooks/app-store-readiness.md#todo)) |
