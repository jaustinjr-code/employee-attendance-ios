# Coding Guidelines

These are the rules a change is reviewed against. Each rule states its reason. Rules marked
**[CI]** are enforced mechanically by `scripts/validate.sh`. The rest depend on the reviewer.

---

## Architecture

- **Layering follows [overview.md section 2](architecture/overview.md#layer-rules).** Views take
  a UI-state struct and closures. View models read repositories and seams. Repositories never know
  about view models. Reason: policy stays unit-testable and views stay previewable.
- **A seam for every platform dependency.** Core Location, UserNotifications, MapKit,
  `UIApplication`, and file I/O sit behind a protocol. Reason: unit tests cannot grant
  authorization or deliver region events.
- **Protocol and default implementation in one file**, named after the protocol
  (`LocationTracker.swift` holds `LocationTracker` and `CoreLocationTracker`). Reason: matches the
  Android convention and keeps the seam next to its only production conformer.
- **Hand-wired DI only.** New dependencies take the four-place edit in
  [overview.md section 4](architecture/overview.md#4-dependency-injection). Reason: no framework
  to learn, and the graph is readable in one file.
- **No third-party code without approval.** See [ADR 0004](architecture/decisions/0004-no-third-party-dependencies.md).

---

## Concurrency

- **[CI] Swift 6 language mode, main-actor default isolation.** Data races are compile errors.
- **No suspension inside read-modify-write.** A repository reads current state and writes the new
  state with no `await` between them. Reason: main-actor isolation makes the commit atomic only if
  nothing can interleave.
- **Opt out of the main actor explicitly** with `nonisolated` or a dedicated `actor`, and only for
  I/O or CPU work. Say why in a one-line comment.
- **Every long-lived `Task` has an owner that cancels it.** View model tasks are cancelled when the
  view model is torn down. App-lifetime tasks are stored by `AppStartup`.
- **A startup task that consumes a non-replaying stream subscribes in `prepare()`.**
  `AttendanceAutoClockController.prepare()` subscribes to `ProximityRepository.events`. Reason:
  `AppStartup` calls `prepare()` on every task of a group before any of them runs, so an event a sibling
  delivers in its first slice still finds the subscriber
  ([overview.md section 8](architecture/overview.md#8-constraints-the-architecture-depends-on)).
  Keep `prepare()` synchronous and idempotent.
- **Long-lived closures capture `[weak self]`.** Reason: a repository subscription that captures a
  view model strongly keeps the screen alive.

---

## Naming and files

- Types are `UpperCamelCase`, one primary type per file, file named after it.
- View models end in `ViewModel`, views in `View`, UI-state structs in `UiState`, fakes start with
  `Fake`.
- Enum cases are `lowerCamelCase` (`.whenInUse`), even where Android uses `SCREAMING_CASE`.
- Folders follow the package map in [overview.md section 3](architecture/overview.md#3-package-map).

---

## Views and previews

- A screen is a container view that owns or receives the view model, plus a stateless content view
  that takes `UiState` and closures.
- A view model that two destinations share is created once in `RootView`'s `ViewModels` holder. A
  view model for one pushed screen is built through `LazyViewModelHost`, as the worksite list and
  form are. Reason: `navigationDestination(for:)` re-runs on every root re-render, so a view model
  built inline there is rebuilt and its state lost.
- Every content view and component has `#Preview("Light")` and `#Preview("Dark")` (the second with
  `.preferredColorScheme(.dark)`). A component with only a light preview is incomplete.
- Colors, fonts, and spacing come from `UI/Theme/`. No literal `Color(red:green:blue:)` or
  `.font(.system(size:))` outside it. Reason: a brand change then touches one folder. A new color
  token gets its contrast row in the `Theme.swift` comment
  ([brand-and-launch.md](features/brand-and-launch.md#palette-and-contrast)).
- In-app icons are SF Symbols available on iOS 17 (`Image(systemName:)`, `Label(_:systemImage:)`).
  Do: `Image(systemName: "chevron.right")` in `SettingsContentView`. Don't: an icon drawn in code or
  added to the asset catalog. Reason: symbols scale with Dynamic Type, adapt to Bold Text and
  Increase Contrast, and need no artwork. Brand imagery (the app icon, `LaunchMark`, the intro
  pieces) comes only from the pack in `design/brand/`, never redrawn.
- Use Dynamic Type text styles (`.body`, `.headline`), never fixed point sizes.

---

## Strings and localization

- Every user-visible string, and every accessibility label, lives in `Localizable.xcstrings`.
  Keys are `feature.element.purpose` (`attendance.clockButton.clockIn`).
- Reference strings with `LocalizedStringResource` or `String(localized:)`. A bare string literal
  in a `Text` is a review finding unless it is a preview fixture.
- Info.plist purpose strings (`NSLocation*UsageDescription`) are `INFOPLIST_KEY_*` build settings
  in `project.pbxproj`, set in both the Debug and Release configurations of the app target. They
  are not in `Localizable.xcstrings`. Reason: the target generates its Info.plist
  (`GENERATE_INFOPLIST_FILE = YES`), and with one language a separate catalog adds a file with
  nothing to translate. When a second language is added, extract them into an
  `InfoPlist.xcstrings` catalog in the same change.

---

## Accessibility

The floor is WCAG 2.2 AA plus Apple's Human Interface Guidelines.

- Every interactive element has an accessibility label. Icon-only buttons always do.
- Decorative images use `.accessibilityHidden(true)` with a comment saying why.
- Tap targets are at least 44 by 44 points. This is above the WCAG 2.5.8 floor of 24 by 24.
- State is not conveyed by color alone. Inside and outside proximity carry text or an icon too.
- Layouts work at the largest accessibility text size without truncating a control. A row that
  lays items side by side uses `AdaptiveStack`, which stacks them at accessibility sizes, as
  `WorksiteRowView` does. Prefer a smaller text style at accessibility sizes (as `LiveClockView`
  does with `Theme.Typography.clockAccessible`) over `minimumScaleFactor`, which undoes the user's
  size choice.
- A destructive action asks first (WCAG 3.3.4), as removing a worksite and Delete All Data do.
- A state change that happens off screen is announced with `AccessibilityNotification.Announcement`,
  as `AttendanceView` does for the clock status.
- A sheet with a dismiss button maps the VoiceOver escape gesture to it with
  `.accessibilityAction(.escape, _:)`.
- Text colors that are not system colors have Increase Contrast variants
  (`traits.accessibilityContrast == .high`, or a contrast appearance in the color set).
- Every interactive element has an `AccessibilityID` for UI tests.

---

## Privacy and logging

- Log with `os.Logger`, one per type, created with `AppLog.logger("<Category>")` so every logger
  shares the `AppLog.subsystem` subsystem. Reason: one subsystem filters the app's whole log stream.
- Coordinates, addresses, and worksite names are interpolated with `privacy: .private`.
- Sensitive data is stored only through `SecureStore`. Never `UserDefaults`.
- User preferences go through `SecureStore` too, never `UserDefaults` (`DefaultPrivacySettingsStore`).
  Reason: Android keeps them in encrypted preferences, and `UserDefaults` is a required-reason API
  that would add a privacy manifest entry.
- Every required-reason API you call is declared in `PrivacyInfo.xcprivacy` in the same change.
- A change to code the privacy policy describes updates `Resources/Legal/privacy_policy.md` in the
  same change ([legal.md](features/legal.md#keeping-the-privacy-policy-true)). Reason: the policy
  ships in the app and at the App Store URL, and a false policy is a review rejection.

---

## Errors

- Validation throws a typed error from the model's `init`. The form catches it and shows a field
  error. Do not re-validate separately in the view model.
- App-lifetime tasks catch, log, and degrade. They never let an error end the task silently or
  crash the app.
- `try!` and `fatalError` are allowed only in previews and tests.

---

## Testing

See [playbooks/testing.md](playbooks/testing.md). A change without the tests that its layer calls
for is incomplete. A bug fix without a regression test that fails before the fix is incomplete.
