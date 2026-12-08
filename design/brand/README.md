# Brand assets

The visual identity for Employee Attendance and how it reaches the iOS app.

## Provenance

The brand pack is Android-oriented. It came from
`/Users/jcaustin/Desktop/code/docs/assets/apps/employee-attendance/employee-attendance-assets.zip` (pack received
and unpacked 2026-12-03). `source/` holds the files used unchanged from it:

| File | What it is |
| --- | --- |
| `source/ic_launcher_background.svg` | flat sky background of the Android adaptive icon |
| `source/ic_launcher_foreground.svg` | the mark: person plus clock badge, on transparent |
| `source/ic_launcher_tile.svg` | the mark on a rounded sky tile |
| `source/overview-sheet.png` | the pack's overview of the identity |
| `source/splash_motion_storyboard.png` | the six-step, 1.7 s splash motion the launch intro follows |

## Palette

| Name | Hex | Use |
| --- | --- | --- |
| Sky | `#A9D2F2` | background (asset `BrandSky`; dark variant `#1B2A38`, a navy, so the launch screen does not flash bright) |
| Apricot | `#FFCF9E` | the clock face. A fill only, never text (`BrandApricot`) |
| Deep blue | `#2E5E8C` | person, hands, wordmark (`BrandDeep`). About 6.8:1 on white |
| White | `#FFFFFF` | the badge ring |

Deep on sky is only 4.3:1, so it is for large text and shapes. The contrast ratio of every text token, in
both appearances, is documented beside the tokens in `UI/Theme/Theme.swift`.

## What was derived for iOS, and how

`ios/` holds the SVGs the iOS icons are made from. The PNGs live in
`EmployeeAttendance/EmployeeAttendance/Assets.xcassets/AppIcon.appiconset/`, 1024 x 1024, rasterized with
`rsvg-convert -w 1024 -h 1024 <svg> -o <png>`.

| Icon | Source | Notes |
| --- | --- | --- |
| Light | `ios/AppIcon-light.svg` | the Android tile's artwork, full-bleed and square (iOS rounds the corners). Re-encoded without an alpha channel, which the App Store requires (`sips -g hasAlpha` reports `no`) |
| Dark | `ios/AppIcon-dark.svg` | transparent background, which iOS draws its dark backdrop behind. The deep-blue person has poor contrast on that backdrop, so the person is sky blue `#A9D2F2`; the hands stay deep blue on the apricot face |
| Tinted | `ios/AppIcon-tinted.svg` | grayscale (white person and ring, mid-gray face, near-black hands) on transparent, which iOS tints |

The in-app vector pieces (`IntroHead`, `IntroShoulders`, `IntroBadge`, `IntroHand`, `LaunchMark`) are the
foreground SVG's shapes cut apart so the intro can move them, all in one `110 130 840 780` view box so they
line up. Dark variants make the person sky blue, for the same reason as the dark icon.

**The dark and tinted icons are derived from the pack, and are placeholders pending designer sign-off.** The
pack supplies no iOS-specific icons. Every brand image in the app comes from the pack; every in-app glyph
is an SF Symbol.

## Not used on iOS

- The Android `ic_stat_notification` (status bar glyph) has no iOS counterpart: iOS shows the app icon on a
  notification.
- Android adaptive-icon XML, mipmap and Play Store PNGs, and `splash_screen_1080x2400.png`.

## Missing assets

The list of what the pack does not supply (the wordmark, final icon art and sign-off on the dark and
tinted icons, an iOS launch mark, App Store artwork) is kept in one place:
[docs/features/brand-and-launch.md](../../docs/features/brand-and-launch.md#missing-assets).
