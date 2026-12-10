import SwiftUI

/// Builds a destination's view model once, the first time it appears, and keeps it for as long as
/// the destination is on the stack.
///
/// `navigationDestination(for:)` re-runs its closure whenever the root re-renders, so building a view
/// model inline there would make (and discard) one each time. Holding it in `@State` and building it in
/// `onAppear` makes exactly one per pushed screen, and a screen pushed again gets a fresh one.
struct LazyViewModelHost<Model: AnyObject, Content: View>: View {
    let make: () -> Model
    @ViewBuilder let content: (Model) -> Content
    @State private var model: Model?

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                Color.clear
            }
        }
        .onAppear {
            if model == nil { model = make() }
        }
    }
}
