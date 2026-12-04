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
