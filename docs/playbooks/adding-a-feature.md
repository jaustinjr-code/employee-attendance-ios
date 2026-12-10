# Adding a Feature

You build a feature in layer order, from the model up to the view, and each layer gets its tests
before the next one starts. Find the row in [android-parity.md](../architecture/android-parity.md)
you are delivering first, and read the matching Android source for behavior. Match the Android
behavior and the iOS structure, not the Kotlin shape.

---

## Before you write code

1. Read [overview.md](../architecture/overview.md) sections 2, 3, and 8.
2. Find the closest existing iOS feature and read it end to end. Once one feature exists, the
   second one is its sibling, not a new design.
3. Read the Android implementation for the parity row. The Android repository is a sibling
   checkout at `../employee-attendance-android`.
4. Check [change-impact-map.md](change-impact-map.md) for every file you will touch.

---

## Steps

1. **Model.** A `struct` that is `Sendable`, `Codable` where it is stored, and `Equatable`.
   Validate in a throwing `init` and throw a typed error. Add a projection function when another
   layer needs a different shape (`WorkLocation.geofenceTarget()`). A projection that can fail
   returns an optional and logs, so callers skip the value instead of crashing.
2. **Seam.** Anything that touches Core Location, UserNotifications, MapKit, `UIApplication`, or
   the file system gets a protocol in the same file as its default implementation
   (`LocationTracker.swift` holds `protocol LocationTracker` and `CoreLocationTracker`).
3. **Repository.** `@MainActor final class` with a private `CurrentValueSubject` and a public
   `AnyPublisher` plus a synchronous `currentX` read named after it (`activeWorkLocation` and
   `currentActiveWorkLocation`). Persist through `SecureStore`, and when `load` throws
   `SecureStoreError.unavailable`, run in memory and do not write that key. `DegradedPersistence`
   holds that latch, and a single setting with a default wraps `DegradedSetting` instead
   ([steps](../features/storage-and-proximity.md#adding-a-persisted-repository)). **A new
   `SecureStore`-backed store must conform to `Reseedable` and be added to the reseeder list in
   `DefaultAppContainer`, before proximity.** Otherwise it never recovers from a locked launch. Give
   it a `clearAll()` and call it from `DefaultAppDataEraser.eraseAll()`. No `await` between
   reading and writing state. Mirror to a remote data source through `BestEffortMirror`, as
   `DefaultWorkLocationRepository` does.
4. **Wire it.** Add the property to the `AppContainer` protocol, implement it as a `lazy var` in
   `DefaultAppContainer`, add it to `UITestAppContainer`, and pass it into the consuming view
   model's `make(_:)` factory. A new platform seam also gets a `make<Seam>` factory parameter on
   `DefaultAppContainer.init` that defaults to the real implementation, and `UITestAppContainer`
   passes a fake through it (`makeGeofenceRegistrar: { UITestGeofenceRegistrar() }`). Put the
   UI-test fake in `App/`, next to `UITestLocationSeams.swift`. Keep a dependency that only
   app-lifetime coordination may use as a `private lazy var` and leave it off the protocol, as
   `geofenceRegistrar` and `locationTrackingController` are. The rules and the current list of
   factory parameters are in [overview.md section 4](../architecture/overview.md#4-dependency-injection).
   App-lifetime work is a `StartupTask` in `makeAppStartup()`. If it subscribes to a stream that does
   not replay, it subscribes in `prepare()`
   ([overview.md section 8](../architecture/overview.md#8-constraints-the-architecture-depends-on)).
5. **View model.** `@MainActor @Observable final class`. Expose one `UiState` struct with raw
   fields plus derived computed properties, so views never re-derive policy.
6. **Views.** A container view owns the view model and passes `uiState` and closures to a
   stateless content view. The content view gets `#Preview("Light")` and `#Preview("Dark")`.
7. **Strings and identifiers.** Every visible string goes in `Localizable.xcstrings`, keyed
   `feature.element.purpose`. Every interactive element gets an `AccessibilityID`.
8. **Route.** A new screen is a `case` on `Route` and a branch in `RootView`'s
   `navigationDestination(for:)`. Build a view model that only that screen uses through
   `LazyViewModelHost` ([coding-guidelines.md](../coding-guidelines.md#views-and-previews)).
9. **Info.plist and capabilities.** Purpose strings are `INFOPLIST_KEY_*` build settings on the
   app target. Dictionary and array keys go in `Info.plist`. See "Adding an Info.plist key" below.
10. **Tests**, per [testing.md](testing.md).
11. **Docs.** Flip the parity row to `Built`, update the overview package map status, and add or
    update `docs/features/<feature>.md`. If the feature stores, sends, or deletes user data, or
    posts a notification, update `Resources/Legal/privacy_policy.md`
    ([legal.md](../features/legal.md#keeping-the-privacy-policy-true)) and recheck
    [app-store-readiness.md](app-store-readiness.md).

---

## Adding an Info.plist key

The app target generates its Info.plist (`GENERATE_INFOPLIST_FILE = YES`). Simple string keys go
in the target's build settings as `INFOPLIST_KEY_<Key>`, for example
`INFOPLIST_KEY_NSLocationWhenInUseUsageDescription`. Set the key in both the Debug and the Release
configuration of the `EmployeeAttendance` target. A key set in Debug only passes every local run and
is missing from the shipped build.

Purpose strings (`NS*UsageDescription`) follow the same rule and stay out of
`Localizable.xcstrings`. While the app has one language there is no `InfoPlist.xcstrings`. When a
second language is added, localize them by extracting an `InfoPlist.xcstrings` catalog in that
change. The reasoning is in
[coding-guidelines.md](../coding-guidelines.md#strings-and-localization).

Dictionary and array keys go in the real file, `EmployeeAttendance/EmployeeAttendance/Info.plist`.
Today it holds only `UILaunchScreen`. Add your key to that file, and keep it to keys that cannot
be `INFOPLIST_KEY_*` settings. Xcode merges the file with the generated keys, because the target
sets both `GENERATE_INFOPLIST_FILE = YES` and `INFOPLIST_FILE = EmployeeAttendance/Info.plist`, in
Debug and Release. The file is listed in the synchronized root group's `membershipExceptions` so
it is not also copied as a resource. Without that exception the build fails with "Multiple
commands produce Info.plist". A new background mode or entitlement also changes
[overview.md](../architecture/overview.md) and the `project.pbxproj` and `Info.plist` rows in
[change-impact-map.md](change-impact-map.md). The app declares no `UIBackgroundModes` on purpose
([ADR 0005](../architecture/decisions/0005-significant-change-background-producer.md)), so adding
one needs a new ADR, a privacy policy change, and a fresh pass through
[app-store-readiness.md](app-store-readiness.md).

---

## Anti-patterns

| Don't | Do |
| --- | --- |
| Create a `CLLocationManager` in a view model or view | read `LocationStateRepository` or `LocationPermissionRepository` |
| Pass `AppContainer` into a view | add a field to the `UiState` struct |
| Compare `CLAuthorizationStatus` at a call site | use `LocationAccessLevel`'s derived booleans |
| Build a view model per destination when it is meant to be shared | create it once in `RootView` |
| Request authorization at launch, from `init`, or on a scene change | request only from a dialog-button tap (overview section 8) |
| Request authorization or touch the region from a launch task | read the current grant only, and keep region work in the gated coordinator (overview section 8) |
| Add `UIBackgroundModes` for a location stream | use region monitoring or significant-change monitoring (ADR 0005) |
| Subscribe to a non-replaying stream inside a startup task's `run()` | subscribe in `prepare()`, which `AppStartup` calls before any task runs |
| Subscribe a store to `ProtectedDataSignal` | conform it to `Reseedable` and list it in `protectedDataReseeder`, before proximity |
| Set the notification center's delegate from a view or a gated task | install it in `installNotificationHandling()`, which `AppDelegate` calls during launch |
| `await` inside a repository's read-modify-write | compute, then commit synchronously on the main actor |
| Add a Swift package to solve a design problem | compose it from repository, seam, and view model, or ask first |
| Hardcode a color or font | use `UI/Theme/` tokens |
| Draw an in-app icon or add icon artwork | use an SF Symbol available on iOS 17. Brand art comes only from `design/brand/` |
| Log a coordinate or address with default privacy | `logger.debug("\(lat, privacy: .private)")` |
