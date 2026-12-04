# 0002: Protected file storage for sensitive data

Status: Accepted (2026-12-02)

## Context

Android stores worksite coordinates, attendance history, proximity state, and settings in
`EncryptedSharedPreferences` so a rooted device or a backup extraction cannot read them. The iOS
app must deliver the same protection (parity row N1). It must also read proximity state during a
background relaunch, which can happen while the device is locked.

## Decision

A `SecureStore` protocol saves and loads `Codable` values by key. The default
`ProtectedFileStore` writes one JSON file per key under Application Support with
`FileProtectionType.completeUntilFirstUserAuthentication` and sets
`URLResourceValues.isExcludedFromBackup = true`. Writes are atomic (`Data.write(to:options:)` with
`.atomic`) and go through a serial actor. `InMemorySecureStore` backs unit tests.

## Consequences

- Data is encrypted by the OS with a key that is unavailable before the first unlock after boot.
  It is readable after that, which background relaunch requires.
- Data is excluded from iCloud and device backups, so a restore to a new phone starts empty. That
  matches the Android behavior.
- Complete protection (`.complete`) is ruled out because a region event while locked would fail
  to read proximity state and drop a departure.
- There is no migration path from an earlier format because there is no earlier format. The first
  schema change needs a version field. Every stored type carries `schemaVersion` from day one.

## Alternatives considered

- Keychain: suited to small secrets, not a growing attendance log.
- `UserDefaults`: stored as a plain plist and included in backups.
- SwiftData or Core Data: adds a persistence framework for a few small documents, and the app
  template's SwiftData code was never used.

## Amendment (2026-12-02): consequences of unreadable entries

These consequences were found while building `ProtectedFileStore`. The decision is unchanged.

- A file that exists but cannot be read (for example, protected data is unavailable before the
  first unlock after boot) makes `SecureStore.load` throw `SecureStoreError.unavailable`. Only
  file-not-found is cached as absent, so a later read can succeed once the data is readable. A
  repository that sees `unavailable` at construction seeds empty state, keeps working in memory,
  and refuses to write that key, because a write would replace real data with the empty state.
  `DefaultWorkLocationRepository`, `DefaultAttendanceRepository`, and `SecureProximityStateStore`
  all follow this rule.
- A repository seeded during a locked relaunch recovers when protected data becomes available.
  See the next amendment.

## Amendment (2026-12-03): re-seeding when protected data becomes available

The decision is unchanged. This records how a degraded repository recovers.

`Storage/ProtectedDataSignal.swift` defines the `ProtectedDataSignal` seam. Its production
implementation, `UIApplicationProtectedDataSignal`, emits on
`UIApplication.protectedDataDidBecomeAvailableNotification`. `DefaultAppContainer` builds one
instance (`makeProtectedDataSignal`) and passes it to `DefaultAttendanceRepository`,
`DefaultWorkLocationRepository`, `DefaultLocationPermissionRepository`, and `ProximityRepository`.

On the signal each repository calls its `reseed()`. It does nothing when the repository was never
degraded or the entry is still unreadable. Otherwise it reads the entry, merges it with what was
committed in memory while degraded, resets the `canPersist` latch, and writes the merged value. It
is synchronous from read to write, so no other commit can interleave.

| Key | Merge rule |
| --- | --- |
| `attendance_events` | the stored log first, then every event recorded in memory while degraded, in the order recorded. The two sets are disjoint because the in-memory log started empty |
| `work_locations` | stored worksites are kept, except ones removed while degraded. A worksite registered while degraded replaces a stored one with the same id and is otherwise appended. The active worksite is the in-memory one if it is still present, else the stored one, else the first |
| `location_permission` | `dismissedPrompts` is the union of stored and in-memory, and `hasRequestedAlways` is true if either is. A "Maybe Later" cleared while degraded comes back after the re-seed |
| `proximity_state` | when nothing was committed in memory, the stored state and target are adopted with no event, so the next exit still emits `departed`. Otherwise the in-memory state wins and is written. When the store says `inside` and memory says `outside` for the same target, `departed` is emitted during the re-seed, because the user left while the store could not be read |

Consequences:

- `clearAll()` while degraded removes the unreadable entry and persists from then on, in
  `DefaultAttendanceRepository` and `DefaultWorkLocationRepository`, because deleting everything
  leaves nothing to protect. `DefaultLocationPermissionRepository` keeps its entry, because it
  holds `hasRequestedAlways`, which the operating system remembers however much app data is
  deleted. It clears dismissals in memory only, and the union merge restores the stored ones at
  the re-seed.
  `ProximityRepository` has no `clearAll()`.
- `DefaultAttendanceRepository`, `DefaultWorkLocationRepository`, and
  `DefaultLocationPermissionRepository` subscribe to the signal only while degraded and drop the
  subscription after a successful re-seed. `ProximityRepository` subscribes for its whole lifetime,
  and `SecureProximityStateStore.recoverIfDegraded()` returns `nil` when it was never degraded.
  The four copies of the latch and subscription are a carried follow-up
  ([M8](../../features/location-tracking.md#known-issues-and-follow-ups)).
- The re-seed paths are unit-tested with `FakeProtectedDataSignal` and
  `InMemorySecureStore.setUnavailable(_:forKey:)`. A real locked relaunch is unverified on a device.

## Amendment (2026-12-03): one degraded-persistence helper, and a fifth store

The decision is unchanged. This supersedes two statements in the previous amendment: that
`ProximityRepository` subscribes to the signal for its whole lifetime, and that the four copies of
the latch are a carried follow-up (M8). M8 is resolved.

`Storage/DegradedPersistence.swift` now holds the latch and the subscription that each store used
to copy. Its API:

| Member | What it does |
| --- | --- |
| `load(_:forKey:from:logger:)` | reads the key. Returns the value, or `nil` when there is none. When `SecureStore.load` throws `unavailable` it latches `canPersist` to false and returns `nil`. It does not subscribe |
| `watchIfDegraded(onRecover:)` | subscribes to `ProtectedDataSignal` only when `load` latched. A store calls it last in `init` |
| `watch(onRecover:)` | subscribes without reading or changing the latch, for an owner whose latch lives elsewhere |
| `recover()` | sets `canPersist` back to true and drops the subscription. Safe when not degraded |
| `canPersist`, `isDegraded` | the latch a store checks before every write, and its negation |

The helper owns no merge rule. Each store keeps its own `reseed()`, which reads the key, merges,
and calls `recover()` on success.

`DefaultAttendanceRepository`, `DefaultWorkLocationRepository`,
`DefaultLocationPermissionRepository`, and `DefaultPrivacySettingsStore` use `load`,
`watchIfDegraded`, and `recover`. `ProximityRepository` uses only `watch` and `recover`, because its
write-skip latch lives in `SecureProximityStateStore`. It subscribes only when
`SecureProximityStateStore.isDegraded` is true after seeding, so it no longer holds a subscription
for its whole lifetime.

`DefaultPrivacySettingsStore` is the fifth store on the shared `ProtectedDataSignal`. Its merge rule
joins the table in the previous amendment:

| Key | Merge rule |
| --- | --- |
| `privacy_settings` | a value the user set while degraded wins, because it is newer, and is written. Otherwise the stored value is adopted. With no stored value the default (`reverseGeocodeEnabled = true`) stays |

Its `clearAll()` removes the entry and calls `recover()`, as the attendance and worksite
repositories do.

`FakeProtectedDataSignal.activeSubscriptionCount` lets a test assert that a store holds a
subscription only while degraded (`Storage/DegradedPersistenceTests.swift`).

## Amendment (2026-12-04): one reseeder in a fixed order, and settings over `DegradedSetting`

The decision is unchanged. This supersedes these statements in the 2026-12-03 amendments: that
`DefaultAppContainer` passes the `ProtectedDataSignal` to each store, that each store subscribes
to it while degraded, the `watchIfDegraded(onRecover:)` and `watch(onRecover:)` rows of the
`DegradedPersistence` API table, and that `FakeProtectedDataSignal.activeSubscriptionCount` shows a
store subscribed only while degraded. No store subscribes to the signal any more.

### Why the order now matters

`AttendanceAutoClockController` turns a `departed` event into a clock-out, and it resolves the
event's worksite and reads the clock preference at that moment. After a reboot, a region exit can
relaunch the app before the first unlock. Every store is then degraded, and the exit moves
proximity from `unknown` to `outside` with no event. At the first unlock, `ProximityRepository`'s
re-seed finds `inside` on disk and emits the missed `departed`. With one subscription per store, the
re-seed order would be the order in which the graph happened to create the stores. If proximity
re-seeded before the worksites, the controller would not resolve the worksite and would drop the
clock-out. If it re-seeded before the clock settings, the clock-out would be handled with the
default preference instead of the stored one.

### What changed

`Storage/ProtectedDataReseeder.swift` holds the only subscription to the signal. It takes an
ordered list of `Reseedable` objects (`func reseed()`), holds them weakly, and calls each `reseed()`
synchronously, in list order, every time the signal fires. Nothing can interleave, because every
re-seed runs on the main actor with no suspension. `DefaultAppContainer` owns one instance as a
`private lazy var` and builds it in this order, with proximity last:

1. `DefaultWorkLocationRepository`
2. `DefaultClockNotificationSettingsStore`
3. `DefaultAttendanceRepository`
4. `DefaultLocationPermissionRepository`
5. `DefaultPrivacySettingsStore`
6. `ProximityRepository`

`makeAppStartup()` touches the reseeder, so it exists on a background relaunch with no scene. A
store that conforms to `Reseedable` but is missing from this list never re-seeds, and no test
catches that yet.

`DegradedPersistence` is now the latch only:

| Member | What it does |
| --- | --- |
| `load(_:forKey:from:logger:)` | reads the key. Returns the value, or `nil` when there is none or it cannot be decoded. When `SecureStore.load` throws, it latches `canPersist` to false and returns `nil` |
| `recover()` | sets `canPersist` back to true. Safe when not degraded |
| `canPersist`, `isDegraded` | the latch a store checks before every write, and its negation |

Its initializer takes no argument. `ProximityRepository` no longer holds one: its latch lives in
`SecureProximityStateStore`, and its `reseed()` returns at once unless
`SecureProximityStateStore.recoverIfDegraded()` returns a value.

`Storage/DegradedSetting.swift` is a generic `DegradedSetting<Value: Codable & Equatable>`: one
observable setting with a default, under one key, with the latch, the merge rule, `clearAll()`, and
`reseed()`. `DefaultPrivacySettingsStore` and the new `DefaultClockNotificationSettingsStore` are
thin wrappers over it. Both settings keys are stored in one shape:

```json
{"schemaVersion": 1, "value": true}
```

A value that cannot be decoded, such as an unknown `ClockNotificationPreference` raw value, loads as
the default. The previous `privacy_settings` shape (`schemaVersion`, `reverseGeocodeEnabled`) does
not decode under the new one and also loads as the default. Before the settings screen existed no
code wrote a non-default value under that key, so no stored choice is lost.

Merge rules for the two settings keys. They join the table in the first 2026-12-03 amendment, and
the `privacy_settings` row replaces the one in the second:

| Key | Merge rule |
| --- | --- |
| `privacy_settings` | a value the user set while degraded wins, because it is newer, and is written. Otherwise the stored value is adopted. With no stored value the default (`true`) stays |
| `clock_notification_settings` | the same rule. With no stored value the default (`notifyUndo`) stays |

`clearAll()` on either settings store removes the entry and calls `recover()`, even while degraded.
`ProximityRepository` now has a `clearAll()` too. It sets `unknown`, emits no event, and removes the
entry through `SecureProximityStateStore.clear()`, which also resets that store's latch.

### Consequences

- Building the reseeder creates every store in the list, so a background relaunch with no scene
  now constructs `DefaultLocationPermissionRepository` and the `CLLocationManager` inside its
  `CoreLocationAuthorizer`. Construction reads authorization and never requests it, which
  [overview section 8](../overview.md#8-constraints-the-architecture-depends-on) allows.
- A new `SecureStore`-backed store must conform to `Reseedable` and be added to the list in
  `DefaultAppContainer`, before `ProximityRepository`.
- The tests drive re-seeds with `FakeProtectedDataSignal.drive(_:)`, which builds a real
  `ProtectedDataReseeder` over the given stores, and `fire()`. The order is covered by
  `ProtectedDataReseederTests` and by
  `AppGraphStartupPlacementTests.aDepartureRecoveredByTheReseedAfterUnlockIsClockedOutWithTheStoredPreference`.
  A real locked boot is still unverified on a device.
