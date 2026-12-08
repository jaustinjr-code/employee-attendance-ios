# App Store Readiness

Run this checklist before you submit a build for App Review, and again after any change that
touches location, notifications, stored data, the privacy manifest, or the Info.plist. Each row
names the code or setting that satisfies it, so you can check it rather than trust it.

**Trigger:** a release candidate on `v2`, or a change to any file in the
[privacy policy table](../features/legal.md#keeping-the-privacy-policy-true).

**Prerequisites:** a green `scripts/validate.sh` on the candidate commit
([testing.md](testing.md#the-gate)), a physical iPhone on the Apple Developer team, and access to
App Store Connect for the app.

---

## Decided

These are settled for v1.0. Changing one reopens the rows that depend on it.

| Decision | Where it lives |
| --- | --- |
| iPhone only | `TARGETED_DEVICE_FAMILY = 1` in every configuration of `project.pbxproj`. There are no iPad orientations |
| App Privacy label is Data Not Collected, because v1.0 has no server | `NSPrivacyCollectedDataTypes` is empty in `Resources/PrivacyInfo.xcprivacy`. The remote data sources are stubs |
| Data is kept on the device indefinitely, and the user deletes it with Delete All Data (S3) or by uninstalling | `DefaultAttendanceRepository` has no pruning. `DefaultAppDataEraser.eraseAll()` |
| Display name "Employee Attendance", for now | `INFOPLIST_KEY_CFBundleDisplayName`, Debug and Release. Both location purpose strings use the same name |
| Reverse geocoding is on by default | `PrivacySettingsDefaults`, `reverseGeocodeEnabled = true`. The user turns it off in Settings, under Privacy |
| The privacy policy and support text ship in the app as markdown | `Resources/Legal/privacy_policy.md`, `Resources/Legal/support.md` ([legal.md](../features/legal.md)) |
| No non-exempt encryption | `INFOPLIST_KEY_ITSAppUsesNonExemptEncryption = NO`, Debug and Release |

---

## Checklist by App Review Guideline

| Guideline | Check | How it is met |
| --- | --- | --- |
| 2.1 App Completeness | No placeholder or dead controls | The no-op profile button was removed (parity F7). Every toolbar button opens a screen |
| 2.1 App Completeness | The reviewer can exercise Always location and auto clock | App Review notes, see the TODO below |
| 2.1 App Completeness | Final icon in every appearance | Light is final. Dark and tinted are placeholders ([brand-and-launch.md](../features/brand-and-launch.md#missing-assets)) |
| 2.3 Accurate Metadata | Name, description, and screenshots match what the app does | No server sync, no accounts, no history beyond attendance. Metadata is a TODO |
| 2.5.4 Multitasking | Background location is used only for its purpose | No `UIBackgroundModes` key. Background work is significant-change monitoring and one `CLMonitor` region, both of which relaunch the app without a background mode ([ADR 0005](../architecture/decisions/0005-significant-change-background-producer.md)) |
| 4.0 Design | Launch and first screen follow the HIG | Static launch screen from `UILaunchScreen`. The intro lasts at most 1.7 s, skips on tap, and is skipped under Reduce Motion (cross-fade instead), VoiceOver, and a due permission prompt ([brand-and-launch.md](../features/brand-and-launch.md#the-launch-intro)) |
| 4.0 Design | Accessibility | Parity N6: Dynamic Type with `AdaptiveStack` reflow, VoiceOver labels and announcements, Increase Contrast variants, 44 by 44 pt targets |
| 5.1.1 Data Collection and Storage | Purpose strings explain each location use | `INFOPLIST_KEY_NSLocationWhenInUseUsageDescription` and `INFOPLIST_KEY_NSLocationAlwaysAndWhenInUseUsageDescription` |
| 5.1.1 Data Collection and Storage | A privacy policy in the app and at a URL in App Store Connect | In the app: Settings, Legal. The URL is a TODO |
| 5.1.1 Data Collection and Storage | Permission is asked for only when needed, and the app works without it | Location is requested only from a rationale tap. Always is offered only once a worksite is active (parity P4). Without location the app is a manual timeclock |
| 5.1.1 Data Collection and Storage | Data deletion | No accounts exist, so account deletion does not apply. Delete All Data removes everything the app stored ([settings-and-notifications.md](../features/settings-and-notifications.md#deleting-all-data)) |
| 5.1.2 Data Use and Sharing | No tracking, no sharing | `NSPrivacyTracking` false, `NSPrivacyTrackingDomains` empty, no analytics or advertising code |
| 5.1.5 Location Services | Location serves a feature the user sees, and Always is justified | Region monitoring clocks the user in and out when the app is closed. Significant-change runs only with Always and an active worksite. No location is sent to the developer |

---

## Privacy manifest and the App Privacy label

`Resources/PrivacyInfo.xcprivacy` declares:

| Key | Value | Why |
| --- | --- | --- |
| `NSPrivacyTracking` | false | no tracking |
| `NSPrivacyTrackingDomains` | empty | no tracking domains |
| `NSPrivacyCollectedDataTypes` | empty | Data Not Collected: nothing leaves the device for the developer. Address lookups and map tiles go to Apple |
| `NSPrivacyAccessedAPITypes` | empty | the app calls no required-reason API (no `UserDefaults`, file timestamps, boot time, or disk space) |

In App Store Connect, answer the App Privacy questions as Data Not Collected. Server sync, analytics,
or crash reporting changes all of this: declare each data type sent off the device in the
manifest, update the label, and update the privacy policy in the same change.

---

## Export compliance

`ITSAppUsesNonExemptEncryption` is `NO`. The app uses only the encryption iOS provides (file
protection, HTTPS inside Apple frameworks). Confirm the answer in App Store Connect when you upload
the first build (TODO below).

---

## TODO

<!-- TODO(developer): each row below is waiting on a decision or an asset from the developer. -->

| Item | Waiting on |
| --- | --- |
| Publish `privacy_policy.md` and `support.md` at public URLs for the App Store Connect Privacy Policy URL and Support URL fields. The files can be published as-is, for example with GitHub Pages | developer |
| Support URL | developer |
| Final display name | developer |
| Export compliance confirmation in App Store Connect | developer |
| App Review notes: why the app asks for Always location, and how to test it (register a worksite at the reviewer's location, grant Always, leave and return, or use the manual clock) | developer |
| A Profile screen spec, if one is wanted (parity F7) | developer |
| Final icon art, and designer sign-off on the dark and tinted icons | developer and designer |
| Wordmark art or font | designer |
| App Store screenshots and metadata | developer |

---

## Device checks before submission

None of these run in `scripts/validate.sh`. Run each on a physical iPhone with a release build and
record the result in the release pull request.

1. **Significant-change relaunch.** Grant Always, register an active worksite, terminate the app
   from the app switcher, and travel more than 500 m. Confirm in Console (subsystem from
   `AppLog.subsystem`, category `TrackingLaunchTask`, with debug messages included) that the app
   relaunched and logged `launch sync: producer=background`.
2. **`CLMonitor` relaunch.** With the app terminated, leave and re-enter the worksite radius.
   Confirm the clock-out and clock-in were recorded.
3. **Relaunch before first unlock.** Restart the phone, do not unlock, cross the worksite boundary,
   then unlock. Confirm the departure is clocked out with the stored preference, and that with no
   worksite registered, significant-change monitoring stops after the unlock.
4. **Notification actions from a terminated app.** Under Notify me (with undo) and Ask me to
   confirm, trigger a card, terminate the app, and tap Undo or Confirm. Confirm the device asks to
   unlock first and the record changes.
5. **Instruments Leaks (N11).** Profile the release build with the Leaks template across the home
   screen, worksites, settings, a legal document, and an auto clock event
   ([testing.md](testing.md#leak-checks)).
6. **VoiceOver.** Walk every screen with VoiceOver on, including the clock status announcement and
   the escape gesture on the permission sheet.
7. **Launch screen.** Cold-launch in light and dark mode and confirm the mark and background render
   with no flash.

---

## Rolling back

If a check fails after submission, withdraw the build from review in App Store Connect, fix the
cause on a branch from `v2`, and run this checklist again from the top. If a released build is at
fault, submit a fixed build. Data stays on users' devices and no server state needs reverting.
