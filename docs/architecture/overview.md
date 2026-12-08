# Architecture Overview

The iOS app is a single-target SwiftUI app that reaches feature parity with the Android app in
`employee-attendance-android`. It tracks which registered worksite the user is at and records
attendance (clock in, clock out) manually or automatically on arrival and departure.

This document is the **target architecture**. Each component in the package map carries a status.
`Planned` means the design is agreed and the code does not exist yet. When a component lands, the
implementing change flips it to `Built` in the same pull request. `Partly built` names the types
in the folder that are still `Planned`. The parity matrix in
[android-parity.md](android-parity.md) tracks the same status per feature and requirement.

---

## 1. Shape of the system

One Xcode target (`EmployeeAttendance`), one process, no DI framework, no third-party packages.
State flows one direction: platform sources, then repositories, then view models, then stateless
SwiftUI views. User intent flows back as closures.

Three properties make this app harder than a typical SwiftUI sample. Each one is a source of
coupling you need to know about before you change location code.

1. **Two producers of location, one consumer set.** Significant-change monitoring (Always
   authorization) and a view-model-owned foreground collector (When In Use, and Always while a
   scene is active) both publish into the same `LocationStateRepository`. Consumers never know
   which one supplied a fix.
2. **Two producers of proximity, one state.** OS region monitoring (`CLMonitor` events) and in-app
   distance math both commit into the same `ProximityRepository`. It dedupes and emits one event
   stream.
3. **Background relaunch is a first-class case.** iOS terminates a suspended app and relaunches it
   in the background, with no scene and no UI, to deliver a region event or a significant-change
   fix. Proximity state is persisted and re-seeded at construction so a departure after relaunch is
   still a departure.

---

## 2. Layers

```mermaid
flowchart TB
    subgraph Presentation["Presentation: SwiftUI + @Observable view models"]
        RV["RootView<br/>NavigationStack(path: [Route])"]
        AV["AttendanceView"]
        LDV["LocationDetailView"]
        LPH["LocationPermissionHost<br/>(view modifier)"]
        AVM["AttendanceViewModel"]
        LVM["LocationViewModel"]
        LPVM["LocationPermissionViewModel"]
    end

    subgraph Coordination["Coordination: app-scoped"]
        AD["AppDelegate"]
        DIC["AppContainer / DefaultAppContainer"]
        AST["AppStartup + ForegroundGate"]
        LFC["LocationFeatureCoordinator"]
        GER["GeofenceEventRelay"]
        AAC["AttendanceAutoClockController"]
        TLT["TrackingLaunchTask"]
    end

    subgraph Domain["Domain and state: repositories"]
        LPR["LocationPermissionRepository"]
        WLR["WorkLocationRepository"]
        LSR["LocationStateRepository"]
        PR["ProximityRepository"]
        AR["AttendanceRepository"]
    end

    subgraph Platform["Platform edges: Core Location, UserNotifications, MapKit"]
        CLT["CoreLocationTracker"]
        RM["RegionMonitor (CLMonitor)"]
        CN["ClockNotifier (UNUserNotificationCenter)"]
        FS["ProtectedFileStore"]
    end

    RV -->|routes| AV & LDV
    AV -->|reads UI state| AVM & LVM
    LDV -->|reads UI state| LVM
    LPH -->|reads UI state| LPVM
    AD -->|owns| DIC
    AD -->|runs| AST
    AST -->|starts at launch| GER & AAC & TLT
    AST -->|starts once foreground| LFC
    TLT -->|permission, worksite| LPR & WLR
    LFC -->|permission, worksite, fixes| LPR & WLR & LSR
    LFC -->|register / clear| RM
    LFC -->|onLocation / reset| PR
    RM -->|GeofenceTransition| GER
    GER -->|onGeofenceTransition| PR
    CLT -->|fixes| LSR
    PR -->|Arrived / Departed| AAC
    AAC -->|record| AR
    AAC -->|post| CN
    PR & WLR & AR & LPR -->|persist| FS
```

The diagram omits `PrivacySettingsStore` and `ClockNotificationSettingsStore` (the controller reads
the preference on every event), the `AddressGeocoder` and `AddressAutocomplete` seams, the worksite,
settings, and legal screens with `LegalDocumentSource`, the launch intro, `AppDataEraser` with its
`CacheCleaner`, and the repositories `LocationViewModel` reads. They follow the same layering and
are listed in the package map. It omits the notification response path
(`ClockNotificationDelegate` into `ClockActionHandler`, which writes `AttendanceRepository`), drawn
in [../features/settings-and-notifications.md](../features/settings-and-notifications.md#what-an-action-tap-does),
and `ProtectedDataReseeder`, which re-seeds the stores (section 5). It also omits
`LocationTrackingController`, which both `TrackingLaunchTask` and `LocationFeatureCoordinator` sync
and which owns significant-change monitoring (`SignificantLocationMonitor`), and the
`ProtectedDataSignal` seam. The tracking wiring is drawn in
[../features/location-tracking.md](../features/location-tracking.md).

### Layer rules

| Layer | May depend on | Must never depend on |
| --- | --- | --- |
| Views (`*View.swift`, components) | UI-state structs, closures, `LocalizedStringResource`, design tokens | repositories, `AppContainer`, `CLLocationManager`, `UNUserNotificationCenter` |
| View models (`@Observable` classes) | repositories, seam protocols | views, `UIApplication`, `CLLocationManager` |
| Coordination (`LocationFeatureCoordinator`, `GeofenceEventRelay`, `AttendanceAutoClockController`, `TrackingLaunchTask`) | seam protocols and repositories | concrete platform classes, views |
| Repositories | domain models, store seams | view models, views |
| Platform edges | Apple frameworks | view models, views |

`LocationPermissionHost` is the deliberate exception. It is a view modifier that calls
`UIApplication.shared.open(_:)` for the Settings round trip, because that call belongs to the view
layer. It reads its state from `LocationPermissionViewModel` and never from a repository.

---

## 3. Package map

Paths are relative to `EmployeeAttendance/EmployeeAttendance/`. The target uses Xcode synchronized
folders (`PBXFileSystemSynchronizedRootGroup`), so a Swift file you add under this folder is
compiled with no `project.pbxproj` edit.

| Folder | Owns | Key types | Status |
| --- | --- | --- | --- |
| `App/` | app entry, app delegate, root navigation, scene-phase handling, the intro context, UI-test graph | `EmployeeAttendanceApp`, `AppDelegate`, `RootView`, `Route`, `LazyViewModelHost`, `IntroPolicy.Context.current(permissionPromptDue:)` (in `IntroContext.swift`), `UITestAppContainer`, `UITestLaunchOptions`, `UITestFix`, `UITestWorksiteSeed`, and `UITestAttendanceSeed` (in `UITestLaunchOptions.swift`), `UITestAccess`, `UITestLocationAuthorizer` and `UITestNotificationAuthorizer` (in `UITestAuthorizers.swift`), `UITestGeofenceRegistrar`, `UITestLocationTracker`, `UITestSignificantLocationMonitor`, and `UITestProtectedDataSignal` (in `UITestLocationSeams.swift`), `UITestAddressGeocoder`, `UITestAddressAutocomplete`, `UITestClockNotifier`, and `UITestCacheCleaner` (in `UITestAddressSeams.swift`) | Built. `Route` has five cases: `.settings`, `.legalDocument(id:)`, `.locationDetail`, `.worksites`, `.worksiteRegistration`. `RootView` turns `scenePhase` into `LocationViewModel.onSceneBecameActive()` and `onSceneBecameInactive()`, and overlays the intro |
| `DI/` | hand-wired object graph | `AppContainer`, `DefaultAppContainer` | Built. `makeAppStartup()` builds `ProtectedDataReseeder`, then passes `AttendanceAutoClockController`, `GeofenceEventRelay`, and `TrackingLaunchTask` as launch tasks and `LocationFeatureCoordinator` as a foreground task. `makeForegroundLocationCollector()` builds a new collector for `LocationViewModel`. `installNotificationHandling()` installs the notification delegate and registers the categories |
| `Startup/` | when app-lifetime coordination may begin, logging subsystem | `AppStartup`, `StartupTask` (with a default no-op `prepare()`), `ClosureStartupTask`, `ForegroundGate`, `UIApplicationForegroundGate`, `AppLog` | Built |
| `Storage/` | encrypted-at-rest persistence seam, ordered best-effort remote mirroring, recovery after a locked launch | `SecureStore` and `ProtectedFileStore` (both in `SecureStore.swift`), `SecureStoreError`, `InMemorySecureStore`, `BestEffortMirror`, `ProtectedDataSignal` and `UIApplicationProtectedDataSignal`, `DegradedPersistence`, `DegradedSetting`, `Reseedable` and `ProtectedDataReseeder` (both in `ProtectedDataReseeder.swift`) | Built. `DegradedPersistence` is the latch only. `DegradedSetting` is one persisted setting with a default, under both settings stores. `ProtectedDataReseeder` holds the one signal subscription and re-seeds six stores in a fixed order, see [../features/storage-and-proximity.md](../features/storage-and-proximity.md#adding-a-persisted-repository) |
| `Attendance/` | attendance log, auto clock, notification strategies | `AttendanceEvent`, `AttendanceRepository` and `DefaultAttendanceRepository`, `AttendanceRemoteDataSource`, `AttendanceLocationID`, `AttendanceAutoClockController`, `ClockNotificationStrategy`, `ClockNotificationContent`, `ClockNotifier` and `UserNotificationClockNotifier`, `ClockNotificationPayload`, `ClockNotificationRequest`, `ClockNotificationIdentifiers`, and `ClockNotificationCatalog` (all in `ClockNotifier.swift`), `ClockActionHandler` and `ClockNotificationDelegate` (both in `ClockActionHandler.swift`) | Built. See [../features/settings-and-notifications.md](../features/settings-and-notifications.md) |
| `Legal/` | the bundled legal documents and the support contact | `LegalDocument` and `SupportContact` (both in `LegalDocument.swift`), `LegalDocumentSource`, `BundleLegalDocumentSource`, and `LegalDocumentError` (all in `LegalDocumentSource.swift`), `LegalText` and `LegalBlock` (both in `LegalText.swift`) | Built. See [../features/legal.md](../features/legal.md) |
| `Location/` | orchestration of the location feature | `LocationFeatureCoordinator` | Built. See [../features/location-tracking.md](../features/location-tracking.md) |
| `Location/Permission/` | authorization model, prompt state, requesting grants | `LocationAccessLevel`, `LocationPermissionState`, `LocationPermissionPrompt` and `LocationPermissionPromptState`, `LocationAuthorizer` and `CoreLocationAuthorizer`, `NotificationAuthorizer` and `UserNotificationAuthorizer`, `LocationPermissionRepository` and `DefaultLocationPermissionRepository` | Built. See [../features/location-permissions.md](../features/location-permissions.md) |
| `Location/Tracking/` | producing fixes, power policy, significant-change monitoring and its launch-time re-arm | `LocationSample`, `LocationRequestConfig`, `LocationPriority`, `MinimumIntervalFilter`, `LocationPowerPolicy`, `LocationProducer`, `LocationTracker` and `CoreLocationTracker`, `LocationStateRepository`, `DefaultLocationStateRepository`, `TrackingStatus` (all in `LocationStateRepository.swift`), `SignificantLocationMonitor` and `CoreLocationSignificantMonitor`, `LocationTrackingController`, `TrackingLaunchTask`, `ForegroundLocationCollector` and `DefaultForegroundLocationCollector` | Built. `LocationViewModel` owns the one `DefaultForegroundLocationCollector` that runs. `BackgroundLocationSession`, `AppActivationSignal`, `revalidate()`, and `LocationRequestConfig.background` were removed ([ADR 0005](decisions/0005-significant-change-background-producer.md), [legacy.md](legacy.md)) |
| `Location/Proximity/` | inside and outside decisions and events | `GeofenceTarget`, `ProximityState`, `ProximityEvent`, `ProximityCalculator`, `ProximityRepository`, `ProximityStateStore` and `SecureProximityStateStore`, `ProximityUpdater` | Built. `LocationFeatureCoordinator` feeds it fixes and `GeofenceEventRelay` feeds it region events. See [../features/storage-and-proximity.md](../features/storage-and-proximity.md) |
| `Location/Geofence/` | OS region registration and delivery | `GeofenceRegistrar`, `RegionMonitor`, `RegionRegistrationPlan`, `GeofenceTransition`, `GeofenceRegistrationError` (all in `GeofenceRegistrar.swift`), `GeofenceEventRelay` | Built |
| `Location/Registration/` | worksite model, store, geocoding, autocomplete | `WorkLocation`, `RadiusOption`, `WorkLocationRepository` and `DefaultWorkLocationRepository`, `WorkLocationRemoteDataSource`, `AddressGeocoder` and `PlatformAddressGeocoder`, `GeocodedPoint`, `AddressLookupError`, `AddressLookupFormatting`, `CancellableLookup` (all in `AddressGeocoder.swift`), `AddressAutocomplete` and `MapKitAddressAutocomplete`, `AddressSearchBias`, `AddressSuggestion` (all in `AddressAutocomplete.swift`) | Built. See [../features/worksites.md](../features/worksites.md) |
| `Settings/` | persisted user preferences, delete all data | `ClockNotificationPreference`, `ClockNotificationSettingsStore` and `DefaultClockNotificationSettingsStore` (key `clock_notification_settings`), `PrivacySettingsStore`, `PrivacySettingsDefaults`, and `DefaultPrivacySettingsStore` (key `privacy_settings`), `EraseGeneration`, `CacheCleaner` and `SystemCacheCleaner`, `AppDataEraser` and `DefaultAppDataEraser` (all four in `AppDataEraser.swift`) | Built |
| `Units/` | distance display | `MeasurementSystem`, `DistanceFormatter` | Built. The measurement system comes from the locale until the units setting exists |
| `UI/Attendance/` | home screen, live clock, clock button | `AttendanceView`, `AttendanceContentView`, `AttendanceViewModel`, `AttendanceUiState`, `AttendanceUiState.Status.message` (in `AttendanceUiState+Presentation.swift`), `ClockCardView`, `GreetingHeaderView`, `LiveClockView` | Built. `AttendanceContentView` picks one location control from `LocationUiState`, see [../features/attendance-home.md](../features/attendance-home.md#the-location-control) |
| `UI/Location/` | location view model, detail screen, map, pill, chips, notices, permission dialogs | `LocationViewModel`, `LocationUiState`, `LocationDetailView`, `LocationDetailContentView`, `WorkLocationMapView`, `MapLockedNoticeView`, `LocationNoticeView`, `LocationPill`, `AddWorksiteChip`, `LocationSetupChip`, `ProximityStatusRow`, `LocationPermissionViewModel`, `LocationPermissionUiState`, `LocationPermissionHost`, `LocationPermissionDialogs`, `LocationPermissionDialogView`, `LocationPermissionDialogContent` | Built |
| `UI/Worksites/` | worksite list and registration form | `WorksitesView`, `WorksitesContentView`, `WorksiteRowView`, `WorksitesViewModel`, `WorksitesUiState`, `WorksiteRegistrationView`, `WorksiteRegistrationContentView`, `WorksiteRegistrationViewModel`, `WorksiteRegistrationUiState` (with `CaptureMode`, `CaptureError`, `CaptureStatus`, `RegistrationField`) | Built. See [../features/worksites.md](../features/worksites.md) |
| `UI/Settings/` | clock notification and privacy settings, delete all data, the Legal section | `SettingsView`, `SettingsContentView`, `SettingsViewModel`, `SettingsUiState`, `ClockNotificationPreference+Presentation.swift` | Built. See [../features/settings-and-notifications.md](../features/settings-and-notifications.md#the-settings-screen) |
| `UI/Legal/` | one legal document, read-only | `LegalDocumentView`, `LegalDocumentContentView`, `LegalDocumentViewModel`, `LegalDocumentUiState` (`loading`, `loaded`, `unavailable`) | Built. See [../features/legal.md](../features/legal.md) |
| `UI/Intro/` | the launch intro over the first screen | `IntroPolicy` (pure: `skip`, `crossFade`, or `full`, and every frame), `IntroOverlayView` | Built. See [../features/brand-and-launch.md](../features/brand-and-launch.md#the-launch-intro) |
| `UI/Theme/` | color, type, and spacing tokens, the accessibility-size layout | `Theme`, `AdaptiveStack` | Built. Brand colors come from the asset catalog, and the contrast table is in `Theme.swift`. `AdaptiveStack` lays children side by side and stacks them at accessibility text sizes |
| `Assets.xcassets` (folder root) | app icon, brand colors, launch and intro artwork | `AppIcon`, `AccentColor`, `BrandSky`, `BrandApricot`, `BrandDeep`, `LaunchMark`, `IntroHead`, `IntroShoulders`, `IntroBadge`, `IntroHand` | Built. Provenance and what is still missing are in [../features/brand-and-launch.md](../features/brand-and-launch.md) |
| `AccessibilityID.swift` (folder root) | accessibility identifiers for UI tests | `AccessibilityID` | Built |
| `Resources/` | `Localizable.xcstrings`, `PrivacyInfo.xcprivacy`, `Legal/privacy_policy.md`, `Legal/support.md` | | Built. Info.plist purpose strings are build settings in `project.pbxproj`, not files here. Synchronized folders copy the two markdown files to the bundle root |
| `Info.plist` (folder root) | Info.plist keys that cannot be build settings | `UILaunchScreen` (`UIColorName` = `BrandSky`, `UIImageName` = `LaunchMark`, `UIImageRespectsSafeAreaInsets` = true) | Built. Merged with the generated `INFOPLIST_KEY_*` settings, see [../playbooks/adding-a-feature.md](../playbooks/adding-a-feature.md#adding-an-infoplist-key). There is no `UIBackgroundModes` key ([ADR 0005](decisions/0005-significant-change-background-producer.md)) |

---

## 4. Dependency injection

There is no DI framework. `DefaultAppContainer` creates every singleton with a `lazy var` and the
`AppDelegate` owns the one instance. The SwiftUI `App` reads it from the delegate adaptor and passes
it into `RootView`, which builds view models.

| Consumer | How it gets dependencies |
| --- | --- |
| View model | constructor parameters, built by a `static func make(_ container: AppContainer)` factory on the view model |
| `AppDelegate` | holds the container directly |
| `ClockNotificationDelegate`, startup tasks | constructor parameters, built by `DefaultAppContainer` as `private lazy var`s |
| View | never. A view receives a UI-state struct and closures, or an `@Observable` view model passed in by its parent |

**Adding a dependency means editing four places:** the `AppContainer` protocol, the
`DefaultAppContainer` implementation, the forwarding property in `UITestAppContainer`, and the consuming view
model's `make` factory.

**A platform seam also gets a factory parameter.** `DefaultAppContainer.init` takes one
`make<Seam>` closure per platform seam, defaulting to the real implementation and called lazily on
first use:

| Parameter | Default |
| --- | --- |
| `makeLocationAuthorizer` | `CoreLocationAuthorizer()` |
| `makeNotificationAuthorizer` | `UserNotificationAuthorizer()` |
| `makeLocationTracker` | `CoreLocationTracker()` |
| `makeSignificantLocationMonitor` | `CoreLocationSignificantMonitor()` |
| `makeGeofenceRegistrar` | `RegionMonitor()` |
| `makeForegroundGate` | `UIApplicationForegroundGate()` |
| `makeProtectedDataSignal` | `UIApplicationProtectedDataSignal()` |
| `makeAddressGeocoder` | `PlatformAddressGeocoder()` |
| `makeAddressAutocomplete` | `MapKitAddressAutocomplete()` |
| `makeClockNotifier` | `UserNotificationClockNotifier()` |
| `makeLegalDocumentSource` | `BundleLegalDocumentSource()` |
| `makeCacheCleaner` | `SystemCacheCleaner()` |

Tests and `UITestAppContainer` swap a seam through these parameters and keep the rest of the
production wiring.

Some of the graph is deliberately not on the `AppContainer` protocol. `geofenceRegistrar`,
`locationTrackingController`, `trackingLaunchTask`, `geofenceEventRelay`, `eraseGeneration`,
`attendanceAutoClockController`, `clockNotificationDelegate`, `locationFeatureCoordinator`,
`protectedDataSignal`, and `protectedDataReseeder` are `private lazy var`s on
`DefaultAppContainer`, and so are the concrete store instances the reseeder lists
(`defaultAttendanceRepository` and the others). Keeping the registrar and the controller private
means no view model can register a second region (G8) or start a second background producer (N2).
`appDataEraser` is on the protocol, but the container builds it over the private registrar, so the
eraser can clear the region without exposing it.

`eraseGeneration` is one `EraseGeneration` shared by `AttendanceAutoClockController` and
`DefaultAppDataEraser`. Neither initializer has a default for it, so a second instance cannot be
created by omission. `eraseAll()` advances it before anything suspends, and a clock notification
queued before that point sees a stale generation and is dropped. The cache cleaner is not a
property: `appDataEraser` calls `makeCacheCleaner()` once, when it is built.

Only `protectedDataReseeder` subscribes to `protectedDataSignal`. It re-seeds the six stores that
can start degraded in one fixed order, with proximity last: `DefaultWorkLocationRepository`,
`DefaultClockNotificationSettingsStore`, `DefaultAttendanceRepository`,
`DefaultLocationPermissionRepository`, `DefaultPrivacySettingsStore`, then `ProximityRepository`.
The reason for the order is in section 8.

The protocol exposes these properties: `secureStore`, `attendanceRepository`,
`workLocationRepository`, `proximityRepository`, `locationPermissionRepository`,
`foregroundGate`, `locationStateRepository`, `locationTracker`, `addressGeocoder`,
`addressAutocomplete`, `privacySettingsStore`, `clockNotificationSettingsStore`, `clockNotifier`,
`notificationAuthorizer`, `legalDocumentSource`, and `appDataEraser`. `clockNotifier` is shared by
the auto clock controller and `WorksitesViewModel` (W2), and neither requests authorization
through it. `notificationAuthorizer` is on the protocol for `SettingsViewModel`, which only calls
the read-only `isAuthorized()`. `legalDocumentSource` is on the protocol for
`LegalDocumentViewModel.make(_:documentId:)`. The protocol also has three methods. `installNotificationHandling()` installs
`ClockNotificationDelegate` on the notification center and registers the categories, and requests
nothing. `makeForegroundLocationCollector()` returns a new `DefaultForegroundLocationCollector` over
the container's tracker, location state, and proximity. It is not a singleton: `LocationViewModel`
owns the one that runs, and `RootView` creates that view model once (section 5). `makeAppStartup()`
builds the reseeder and the startup policy.

UI tests swap the graph. When the app launches with the `-uiTesting` argument, or when
`XCTestConfigurationFilePath` is set (hosted unit tests), `AppDelegate` builds a
`UITestAppContainer`. It forwards every property to a `DefaultAppContainer` built over an
`InMemorySecureStore`, so each run starts empty, nothing touches disk, and the wiring matches
production. It passes UI-test fakes for every platform seam except the foreground gate:
`UITestLocationAuthorizer` and `UITestNotificationAuthorizer` (in `App/UITestAuthorizers.swift`),
so no system prompt appears, and `UITestLocationTracker`, `UITestSignificantLocationMonitor`,
`UITestGeofenceRegistrar`, and `UITestProtectedDataSignal` (in `App/UITestLocationSeams.swift`),
which never deliver a region event or a signal and never start a Core Location service.
`UITestLocationTracker` and `UITestSignificantLocationMonitor` deliver no fix unless
`-uiTestingLocation` names one. `UITestAddressGeocoder` and `UITestAddressAutocomplete` (in
`App/UITestAddressSeams.swift`) answer from fixed values and never touch the network.
`UITestClockNotifier`, in the same file, posts nothing, and `UITestCacheCleaner` removes nothing,
so a UI test never empties the simulator app's real caches. `legalDocumentSource` forwards to the
real bundle reader, because the documents are fixed files. Launch arguments also seed worksites and attendance
through `UITestLaunchOptions` ([../playbooks/testing.md](../playbooks/testing.md#ui-tests)).
`privacySettingsStore`, `clockNotificationSettingsStore`, `appDataEraser`,
`installNotificationHandling()`, and `makeForegroundLocationCollector()` forward to the production
implementations over those seams. `UITestAppContainer.makeAppStartup()` forwards to the real one,
so under `-uiTesting` the launch and foreground tasks run with production placement over those fakes. Hosted unit tests build this
container too, but `AppDelegate` never installs notification handling or runs its startup there
(section 8). Under `-uiTesting` it does both, so the real `ClockNotificationDelegate` is installed
on the real notification center, and the fake notifier registers no categories and posts nothing. See [../playbooks/testing.md](../playbooks/testing.md).

---

## 5. Lifetimes and scopes

| Scope | Created in | Lives as long as | What runs on it |
| --- | --- | --- | --- |
| Launch task | `AppStartup.run()` at launch, stored in `AppDelegate` | the process | `AttendanceAutoClockController`, which subscribes to `ProximityRepository.events` in `prepare()` and records each event, `GeofenceEventRelay`, iterating `GeofenceRegistrar.events()` and committing each transition into `ProximityRepository`, and `TrackingLaunchTask`, which syncs `LocationTrackingController` once in `prepare()` and then, in `run()`, holds a `CombineLatest` of permission and active worksite that re-syncs it on every change until cancelled. `AppStartup` calls `prepare()` on every launch task before it creates the first `Task` |
| Foreground task | `AppStartup` after `ForegroundGate` releases, after `prepare()` on every foreground task | the process | `LocationFeatureCoordinator.run()`: the reconcile loop (permission and active worksite into `LocationTrackingController.sync` and the registrar) and the proximity pipeline (latest fix and active worksite into `ProximityUpdater`). Both end when the task is cancelled |
| In-flight reconcile | `LocationFeatureCoordinator.run()`, one `Task` per input | until the next input or the end of `run()` | one `reconcile(_:)`. A new input cancels it and awaits it before the next starts |
| Significant-change monitoring | `LocationTrackingController`, from `sync` called by `TrackingLaunchTask` or the coordinator | while the selected producer is `background` (Always and an active worksite, or a degraded worksite store at launch) | `CoreLocationSignificantMonitor` over one `CLLocationManager`. Each fix is published into `LocationStateRepository` only while the producer is still `background`. `sync` acts only on transitions, so the two callers never fight. Released with the controller |
| Shared view models | `RootView`, lazily, in its `ViewModels` holder kept in `@State` | `RootView` | `AttendanceViewModel`, `LocationViewModel`, `LocationPermissionViewModel` |
| Per-screen view models | `LazyViewModelHost` in `onAppear`, one per pushed screen | the screen's time on the navigation stack. A screen pushed again gets a new one | `WorksitesViewModel`, `WorksiteRegistrationViewModel`, `SettingsViewModel`, `LegalDocumentViewModel` |
| Launch intro | `RootView.init`, which asks `IntroPolicy.plan` once and keeps the plan in `@State` | until it finishes (at most 1.7 s, or 0.6 s for the cross-fade) or a tap skips it | `IntroOverlayView` over the first screen. It exists only inside a scene, so a background relaunch never builds it ([brand-and-launch.md](../features/brand-and-launch.md#the-launch-intro)) |
| Fire-and-forget view model tasks | `WorksitesViewModel.notifyTask` (the W2 post) and `SettingsViewModel.deleteTask` (the erase) | until the work finishes. Deliberately not cancelled when the screen goes away | one notification post, or one `AppDataEraser.eraseAll()` |
| Notification handling | `AppDelegate`, through `installNotificationHandling()`, before `didFinishLaunchingWithOptions` returns | the process. The center holds `ClockNotificationDelegate` weakly, so `DefaultAppContainer` keeps it | each action tap, handed to `ClockActionHandler` on the main actor |
| Protected-data reseeder | `DefaultAppContainer.makeAppStartup()` | the process. It holds the six stores weakly and its subscription strongly | on each `ProtectedDataSignal` emission, every store's `reseed()` in the fixed order |
| Foreground collector | `LocationViewModel`, from `container.makeForegroundLocationCollector()` | `LocationViewModel`. Stopped in its `deinit` | the high-cadence stream. It runs while the scene is active and the producer is `.foreground` or `.background` (`LocationProducer.shouldRunForegroundCollector(sceneIsActive:)`), and stops when the scene goes inactive or the producer becomes `.none`. `RootView` reports scene-phase changes to `onSceneBecameActive()` and `onSceneBecameInactive()`, wherever the user is in the stack |
| Registration capture stream | `WorksiteRegistrationViewModel`, on a current-location capture or the one-shot autocomplete bias fix | until the first fix, a 15 s timeout, or `onDisappear()` | one balanced `LocationTracker` stream, separate from the producers |
| View model tasks | each `@Observable` view model, cancelled in `deinit` or on view disappear | the view model | UI-state derivation, lookups |
| Repository singletons | `DefaultAppContainer` | the process | hold current-value state and publish changes |

`LocationViewModel` and `LocationPermissionViewModel` are created once in `RootView` and passed to
the attendance and detail destinations, so both destinations **share one instance each**. That is
deliberate: one foreground collector and one permission state. Creating them per destination gives
you two competing foreground streams. A view model that no other screen shares goes through
`LazyViewModelHost` instead. Building it inline in `navigationDestination(for:)` would build and
discard one on every re-render of the root.

An app-lifetime task never lets an error escape. Each `StartupTask` wraps its loop in a `do/catch`
that logs through `Logger` and degrades the feature (for example, falling back to foreground
proximity when region monitoring is unavailable). This is the iOS counterpart of the Android
`CoroutineExceptionHandler` rule from Android issue #49.

---

## 6. Threading and data-race safety

The target builds in Swift 6 language mode with `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` and
approachable concurrency. Data races are compile errors, not code-review findings.

| Where | Isolation |
| --- | --- |
| Repositories, view models, coordinators | `@MainActor` (the default isolation) |
| `CLMonitor` | its own actor. Events are awaited, then committed on the main actor |
| `CLLocationUpdate.liveUpdates` | awaited from a task, committed on the main actor |
| `CLLocationManager` in `CoreLocationSignificantMonitor` | created on the main actor, so Core Location calls its delegate on the main thread. Each fix is published synchronously |
| `ProtectedFileStore` writes | `nonisolated` file I/O off the main actor, through a serial `actor` writer |
| `UNUserNotificationCenterDelegate` callbacks | `nonisolated` entry, hop to the main actor before touching a repository |

`ProximityRepository` is written from two producers. Both reach it on the main actor, so a commit
is atomic **as long as there is no `await` between reading the current state and writing the new
one**. That is the Swift form of the Android `@Synchronized` rule. A suspension point inside
`setState` or `onLocation` is a defect even though it compiles.

---

## 7. Streams and state

Repositories expose state and events through Combine, which ships with the OS and needs no package.

| Android | iOS | Used for |
| --- | --- | --- |
| `StateFlow<T>` | `CurrentValueSubject<T, Never>` exposed as `AnyPublisher` plus a synchronous `currentX` read named after the publisher (`proximity` and `currentProximity`, `activeWorkLocation` and `currentActiveWorkLocation`) | current truth (`proximity`, `workLocations`, `activeWorkLocation`, `attendance`) |
| `SharedFlow<T>` (replay 0) | `PassthroughSubject<T, Never>` exposed as `AnyPublisher` | transitions (`ProximityEvent`) |
| `collectLatest` | `.values` with `for await` inside a task that is cancelled and restarted on change | reconcile loops |
| `stateIn(WhileSubscribed)` | `@Observable` view model properties assigned from a subscription | UI state |

See [decisions/0001-combine-for-repository-streams.md](decisions/0001-combine-for-repository-streams.md).

---

## 8. Constraints the architecture depends on

> Nothing requests authorization or shows a system prompt at launch. The region reconcile
> (`LocationFeatureCoordinator`) runs **behind `ForegroundGate`**, never directly from
> `application(_:didFinishLaunchingWithOptions:)`.

A background relaunch for a region event or a significant-change fix has no scene and no visible
UI. An authorization request made then is ignored or shown at a confusing moment. Location and
notification permission requests therefore happen only when the user taps a button in a rationale
dialog (`LocationPermissionViewModel.onPromptConfirmed`). Creating a repository or view model,
`refresh()`, the delegate push, and every startup task read authorization and never request it. A
tap needs a visible scene, so these requests satisfy the rule without a `StartupTask`.

The gate now guards only the region reconcile. `LocationFeatureCoordinator` is a
`foregroundTasks` entry because a reconcile that ran before the first unlock after boot would read
an empty, degraded worksite store, clear the monitored region, and reset proximity. A scene becomes
active only after the device has been unlocked, when the protected files are readable. `ForegroundGate` fires
on the first `UIApplication.didBecomeActiveNotification`.

> `TrackingLaunchTask` is a **launch task**. It re-arms significant-change monitoring with no
> scene, and treats a degraded worksite store as having a worksite.

iOS relaunches a terminated app for a significant-change fix, but delivers the fix only if the app
starts significant-change monitoring again during that launch. The coordinator waits for the gate,
which a relaunch with no scene never releases, so `TrackingLaunchTask` does it instead.
`prepare()` calls `LocationTrackingController.sync` synchronously, before any task's `run()`, with
`hasActiveWorksite = activeWorkLocation != nil || workLocationRepository.isDegraded`. While the
store is unreadable an empty list proves nothing, so the task assumes a worksite exists. `run()`
holds a `CombineLatest` of `permission` and `activeWorkLocation` that re-applies the same rule on
every change, so when the reseeder publishes the real worksites after the first unlock, monitoring
stops if there is none. With a readable store and no worksite, Always never starts monitoring,
because each move of 500 m would relaunch the app for nothing. The task never touches the region or
proximity: that is the coordinator's job, behind the gate. Both call `sync`, which acts only on
transitions, so they never fight. Moving the coordinator to launch to do this job would break the
rule above. `run()` creates its subscription instead of `prepare()`, which is safe only because
both publishers replay their current value. Moving it into `prepare()` is the first follow-up in
[location-tracking.md](../features/location-tracking.md#known-issues-and-follow-ups).

The inverse of the gate rule also holds. Work that must observe events arriving with **no scene** (a region event
relaunching the app) cannot wait for the gate. The `CLMonitor` must be re-created with the same
name (`RegionMonitor.monitorName`, `"work_location_region"`) and its `events` awaited during
launch, or the relaunch event is lost. The launch task that does this is `GeofenceEventRelay`, a
`launchTasks` entry in `DefaultAppContainer.makeAppStartup()`. Its `run()` iterates
`GeofenceRegistrar.events()` (`RegionMonitor.events()` in production, which opens the monitor on
first call) and commits each transition into `ProximityRepository`. `LocationFeatureCoordinator`
registers and clears regions on the same `RegionMonitor` instance but does not receive its events,
so the gated coordinator never stands between a relaunch and the event.
`AttendanceAutoClockController` is another `launchTasks` entry, for the same reason: the departure
that relaunches the app has no scene, and its clock-out must still be recorded. It posts
notifications but never requests authorization, which keeps it on the launch side.
`ProximityRepository.events` does not replay, so the controller subscribes in
`StartupTask.prepare()`. `AppStartup.run()` calls `prepare()` on every launch task before it creates
the first `Task`, and on every foreground task when the gate releases, before starting them. Array
order inside `launchTasks` therefore does not decide whether an event that arrives in the relay's
first slice finds a subscriber. A task whose `run()` subscribes to a non-replaying stream does that
subscription in `prepare()`, synchronously.
When you add app-lifetime coordination, decide which side of that line it sits on.

> `AppDelegate` installs the notification delegate before
> `application(_:didFinishLaunchingWithOptions:)` returns.

`installNotificationHandling()` sets `ClockNotificationDelegate` as the
`UNUserNotificationCenter` delegate and registers the clock categories. When the user taps Undo or
Confirm on a notification while the app is terminated, iOS launches the app in the background
(the actions carry no `.foreground` option) and delivers the response to whatever delegate is set
by the time launching finishes. A delegate set later, for example from a
view or a foreground task, misses it. The call runs after the hosted-unit-test guard below and
before `makeAppStartup()`, and it requests no authorization, so it does not break the gate rule.

> On the first unlock after a locked launch, the stores re-seed in **one fixed order, with
> `ProximityRepository` last**.

A region exit can relaunch the app before the first unlock after boot, when every store is
degraded. Proximity then moves from `unknown` to `outside` with no event, and its re-seed at unlock
emits the missed `departed`. The auto clock controller handles that event synchronously, so the
worksites must already be readable for it to resolve the target, and the clock preference must be
back for it to pick the stored strategy and not the default. `ProtectedDataReseeder` holds the only
subscription to `ProtectedDataSignal` and calls each store's synchronous `reseed()` in the order
`DefaultAppContainer` lists: worksites, clock settings, attendance, location permission, privacy
settings, proximity. `makeAppStartup()` builds it, so it exists during a relaunch with no scene.
Building it constructs every listed store, including `DefaultLocationPermissionRepository` and its
`CLLocationManager`. That is allowed, because construction reads authorization and never requests
it. A new `SecureStore`-backed store conforms to `Reseedable` and joins the list before proximity.

> `ProximityRepository` keeps **one global proximity state**, not per-target state, even though
> every event carries a `targetId`. This is only safe because `LocationFeatureCoordinator`
> registers exactly one active worksite at a time.

An exit event for target B while inside target A would flip the global state and fire a spurious
`Departed(B)`. Any change that monitors more than one region at once must replace the single state
with the set of target ids currently inside, in the same pull request.

> Hosted unit tests launch the app. `AppDelegate` must not run `AppStartup` or
> `installNotificationHandling()` when `XCTestConfigurationFilePath` is present in the environment.

Without this guard every unit test run starts real Core Location and region monitoring in the test
host, and touches the real notification center, which makes results depend on simulator state.

---

## 9. Technology decisions

| Concern | Choice | Record |
| --- | --- | --- |
| Repository streams | Combine `CurrentValueSubject` and `PassthroughSubject` | [0001](decisions/0001-combine-for-repository-streams.md) |
| Sensitive persistence | JSON files with `FileProtectionType.completeUntilFirstUserAuthentication`, excluded from backup | [0002](decisions/0002-protected-file-storage.md) |
| Region monitoring | `CLMonitor` (iOS 17) | [0003](decisions/0003-clmonitor-region-monitoring.md) |
| Third-party code and the validation gate | none without developer approval. Warnings are errors in CI | [0004](decisions/0004-no-third-party-dependencies.md) |
| Minimum OS | iOS 17.0 (`CLMonitor`, `CLLocationUpdate`, Observation) | [0003](decisions/0003-clmonitor-region-monitoring.md) |
| Background location | significant-change monitoring, no `UIBackgroundModes`. Arrival and departure from `CLMonitor` | [0005](decisions/0005-significant-change-background-producer.md) |
| Device family | iPhone only (`TARGETED_DEVICE_FAMILY = 1`) | [../playbooks/app-store-readiness.md](../playbooks/app-store-readiness.md#decided) |
| Maps and autocomplete | MapKit `Map` and `MKLocalSearchCompleter`, which need no API key | [android-parity.md](android-parity.md) |
| Screenshot tests | not decided. See the open item in [../playbooks/testing.md](../playbooks/testing.md) | |

Superseded designs are recorded in [legacy.md](legacy.md).
