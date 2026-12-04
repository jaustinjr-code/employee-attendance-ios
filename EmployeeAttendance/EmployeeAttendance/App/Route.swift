/// Destinations pushed onto `RootView`'s `NavigationStack(path:)`. Adding a screen means adding a
/// case here and a branch in `RootView`'s `navigationDestination(for:)`.
enum Route: Hashable {
    case settings
    /// The active worksite, its map, and where the user is relative to it (F6).
    case locationDetail
    /// The registered worksites (W1).
    case worksites
    /// The "Add Worksite" form (W3).
    case worksiteRegistration
}
