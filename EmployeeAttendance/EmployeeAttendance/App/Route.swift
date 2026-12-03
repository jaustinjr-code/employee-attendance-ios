/// Destinations pushed onto `RootView`'s `NavigationStack(path:)`. Adding a screen means adding a
/// case here and a branch in `RootView`'s `navigationDestination(for:)`.
enum Route: Hashable {
    case settings
}
