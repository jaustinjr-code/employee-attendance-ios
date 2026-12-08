# Legal Documents and Support

Settings ends with a Legal section: one row per legal document the app ships, then a Contact
Support row. A document row opens the document read-only. The app ships two documents, the
Privacy Policy and Help and Support. This delivers parity row S4, which diverges from Android by
shipping the support document and the Contact Support row. The App Store fields that need the same
text at a public URL are in [app-store-readiness.md](../playbooks/app-store-readiness.md).

Paths are relative to `EmployeeAttendance/EmployeeAttendance/`.

---

## Files

| File | Role |
| --- | --- |
| `Resources/Legal/privacy_policy.md` | the privacy policy text, the single source. It is rendered in the app and can be published as-is at a public URL |
| `Resources/Legal/support.md` | the Help and Support text |
| `Legal/LegalDocument.swift` | `LegalDocument`, the registry (`all`, `document(withId:)`), and `SupportContact` (`email`, `mailtoURL`) |
| `Legal/LegalDocumentSource.swift` | `LegalDocumentSource`, the seam over `Bundle`, with `BundleLegalDocumentSource`, and `LegalDocumentError.unavailable(id:)` |
| `Legal/LegalText.swift` | `LegalBlock` and `LegalText.parse(_:)`, the markdown-subset parser |
| `UI/Legal/LegalDocumentViewModel.swift`, `LegalDocumentUiState.swift` | loads and parses one document: `loading`, `loaded(document:blocks:)`, or `unavailable` |
| `UI/Legal/LegalDocumentView.swift`, `LegalDocumentContentView.swift` | container (sets the navigation title) and stateless body |
| `UI/Settings/SettingsContentView.swift` | the Legal section (`legalSection`) |
| `App/Route.swift`, `App/RootView.swift` | `Route.legalDocument(id:)` and its destination, built through `LazyViewModelHost` |

```mermaid
flowchart LR
    SCV["SettingsContentView.legalSection"]
    RV["RootView"]
    LDVM["LegalDocumentViewModel"]
    LDS["LegalDocumentSource"]
    LT["LegalText.parse"]
    LDCV["LegalDocumentContentView"]
    SCV -->|"onOpenLegalDocument(id)"| RV
    RV -->|"Route.legalDocument(id:)"| LDVM
    LDVM -->|"text(for: LegalDocument)"| LDS
    LDVM -->|markdown| LT
    LT -->|"[LegalBlock]"| LDVM
    LDVM -->|LegalDocumentUiState| LDCV
```

The diagram leaves out the Contact Support row, which is a SwiftUI `Link` to
`SupportContact.mailtoURL` and involves no view model.

---

## The registry

`LegalDocument.all` lists the shipped documents in the order Settings shows them:

| `id` | Resource | Title key | Summary key |
| --- | --- | --- | --- |
| `privacy-policy` | `privacy_policy.md` | `legal.privacyPolicy.title` | `legal.privacyPolicy.summary` |
| `support` | `support.md` | `legal.support.title` | `legal.support.summary` |

The `id` is what the route carries, so it never changes. An unknown id renders as unavailable.
`document(withId:)` returns `nil` for an unknown or missing id.

The text is a bundle resource, not a string-catalog entry, so each document stays one reviewable
file. The target uses synchronized folders, which copy `Resources/Legal/*.md` to the bundle root.
`BundleLegalDocumentSource` looks there first and then in a `Legal` subdirectory. It throws
`LegalDocumentError.unavailable(id:)` when the file is missing or is not UTF-8, and never returns an
empty string for a missing document.

### Adding a document

1. Write `Resources/Legal/<name>.md`. Start it with a `# Title` line, then
   `Effective date: YYYY-MM-DD` as its own paragraph.
2. Add a `static let` to `LegalDocument` with a new stable `id`, title and summary keys, and
   `resourceName`, and add it to `all`.
3. Add the two keys to `Resources/Localizable.xcstrings`.

The Settings row, its accessibility identifier (`settings.legal.<id>`), navigation, and loading
pick it up. `LegalDocumentTests` checks that every entry is in the bundle and opens with a level-1
heading and the effective date.

---

## Supported markdown

`LegalText.parse(_:)` follows Android's `parseLegalText` rules:

| Source | Result |
| --- | --- |
| `# `, `## `, `### ` followed by whitespace | `.heading(level:text:)`, levels 1 to 3 |
| `- ` or `* ` followed by whitespace | `.bullet(_:)`. Following non-blank lines continue the bullet |
| other non-blank lines | joined with spaces into one `.paragraph(_:)` until a blank line or a new block |
| a blank line | ends the paragraph or bullet |

Lines are split on `Character.isNewline`, so Windows line endings parse like Unix ones. Anything
else (emphasis, links, numbered lists, `####`, a marker with no space after it) stays literal text.
That is why the parser does not use `AttributedString(markdown:)`: legal wording has to reach the
reader verbatim, and an unsupported construct should look wrong in review rather than lose
characters silently.

---

## The screens

`LegalDocumentViewModel.make(_:documentId:)` reads `container.legalDocumentSource`. The view model
resolves the id at init. An unknown id is `unavailable` at once and reads nothing. A known one
starts in `loading` and loads in an owned task, cancelled in `deinit`, so the state machine matches
any other source.

| State | Content view | Identifier |
| --- | --- | --- |
| `loading` | a `ProgressView` with an accessibility label | `legal.loading` |
| `loaded` | a scroll view of headings, paragraphs, and bullets. Headings carry the header trait. Fonts are `Theme.Typography.legalTitle`, `legalSection`, and `legalSubsection` | `legal.content`, and `legal.heading` on each heading |
| `unavailable` | a message (`legal.unavailable`) | `legal.unavailable` |

The navigation title is the document's title once loaded, and `legal.title.fallback` before then.

### Settings rows

`SettingsContentView.legalSection` sits after Your data. Each document row shows the title and the
one-line summary, calls `onOpenLegalDocument(document.id)`, and carries
`AccessibilityID.Settings.legalPrefix + document.id`. `SettingsView` passes the closure through to
`RootView`, which appends `Route.legalDocument(id:)`.

### Support contact

`SupportContact.email` (`jaustinjr.connect@gmail.com`) is written once in code. Both documents quote
the same address, and `LegalDocumentTests` checks that they do. The Contact Support row
(`settings.contactSupport`, title `settings.support.contact`) opens `SupportContact.mailtoURL` in the
user's mail app, and is hidden when the URL is `nil`. Changing the address means changing
`SupportContact.email` and both markdown files in the same change.

---

## Keeping the privacy policy true

The policy makes specific claims about the code. **A change to any code path in this table updates
`Resources/Legal/privacy_policy.md`, and its effective date, in the same pull request.** A new
effective date also updates the expected date in `LegalDocumentTests`.

| Policy claim | Code that makes it true |
| --- | --- |
| Stored only on the device, protected until first unlock | `ProtectedFileStore` writes `Application Support/EmployeeAttendance/SecureStore/<key>.json` with `FileProtectionType.completeUntilFirstUserAuthentication` ([ADR 0002](../architecture/decisions/0002-protected-file-storage.md)). Preferences use `SecureStore` too, never `UserDefaults` |
| Excluded from iCloud and iTunes backup | `ProtectedFileStore` sets `isExcludedFromBackup` on the directory and each file |
| No location history, only the latest on-site state and its worksite | `SecureProximityStateStore` stores `state` and `targetId`. `DefaultLocationStateRepository` keeps the latest fix in memory only |
| Address search goes to Apple (MapKit) with the approximate area | `MapKitAddressAutocomplete` over `MKLocalSearchCompleter`, with its `region` set from `AddressSearchBias` |
| Address lookup and reverse lookup go to Apple, and reverse lookup can be turned off | `PlatformAddressGeocoder`: `MKGeocodingRequest` and `MKReverseGeocodingRequest` on iOS 26 and later, `CLGeocoder` on iOS 17 to 25. `WorksiteRegistrationViewModel` reads `PrivacySettingsStore.currentReverseGeocodeEnabled` before a reverse lookup |
| Map imagery comes from Apple Maps | `WorkLocationMapView` (SwiftUI `Map`) |
| No continuous background stream, no blue indicator, region and significant-change monitoring only | `LocationTrackingController`, `SignificantLocationMonitor`, `RegionMonitor`, and no `UIBackgroundModes` ([ADR 0005](../architecture/decisions/0005-significant-change-background-producer.md)) |
| The three notification uses, content generated on the device | `AttendanceAutoClockController` (the Undo card and the Confirm card) and `WorksitesViewModel` (the clock-out on a worksite switch), all through `ClockNotifier` |
| Undo and Confirm need the device unlocked, and hidden previews show "Attendance update" | `ClockNotificationCatalog.categories()`: `.authenticationRequired` on both actions, `hiddenPreviewsBodyPlaceholder` from `ClockNotificationContent.hiddenPreviewPlaceholder` |
| What Delete All Data removes | `DefaultAppDataEraser.eraseAll()`: the monitored region, every `clock.` notification, proximity, attendance, worksites, dismissed prompts, privacy and clock settings, the latest fix, `URLCache.shared`, and the Caches directory |
| What Delete All Data keeps | `DefaultLocationPermissionRepository.clearAll()` keeps `hasRequestedAlways`. The eraser never changes system permissions |
| No server, nothing sent to the developer | `StubWorkLocationRemoteDataSource` and `StubAttendanceRemoteDataSource` do nothing, the app has no network client of its own, and `PrivacyInfo.xcprivacy` declares no collected data |
| Kept until the user deletes it or uninstalls | `DefaultAttendanceRepository` has no pruning. Only `clearAll()` and `undoLast(locationId:)` remove events |
| Contact address | `SupportContact.email` |

Wiring a real backend into either remote data source, adding analytics or crash reporting, adding
a new notification, or changing what `eraseAll()` removes all make the policy false as written. A
backend also changes `PrivacyInfo.xcprivacy` and the App Privacy label
([app-store-readiness.md](../playbooks/app-store-readiness.md#privacy-manifest-and-the-app-privacy-label)).

---

## Testing

| Test | Covers |
| --- | --- |
| `EmployeeAttendanceTests/Legal/LegalTextTests.swift` | headings, bullets, and paragraphs, hard-wrapped lines, blank lines, a heading after text, unsupported markup kept verbatim, markers with no space, empty input, Windows line endings, a lone marker |
| `EmployeeAttendanceTests/Legal/LegalDocumentTests.swift` | unique ids, resolving by id, the registry order, every document in the bundle with an H1 and the effective date, a missing resource throwing `unavailable`, the fake source, the support address in code and in both documents, the policy describing Delete All Data |
| `EmployeeAttendanceTests/UI/LegalDocumentViewModelTests.swift` | loading then loaded, an unreadable document, an unknown or missing id, every shipped document loading from the bundle, release |
| `EmployeeAttendanceUITests/SettingsUITests.swift` | `testLegalSectionOpensThePrivacyPolicyWithItsTitleHeading`, `testLegalSectionListsSupportAndContactSupport` |

`FakeLegalDocumentSource` answers from a dictionary keyed by id and throws `unavailable` for
anything else. UI tests read the real bundled files through `UITestAppContainer`, which forwards
`legalDocumentSource`. No test opens the mail app, and the rendered appearance of the documents is
unverified by automation.
