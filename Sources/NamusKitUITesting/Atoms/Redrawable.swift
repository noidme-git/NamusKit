/// A view drawn off screen that a test draws again, as a screen's next update would: what the drawn waits draw after
/// each turn they give the main actor, so the view runs its tasks, `onChange` and preference changes and draws what
/// they changed.
@MainActor
package protocol Redrawable {
    /// Draws the view again, as its state now stands.
    func redraw()
}

extension Array: Redrawable where Element: Redrawable {
    /// Draws each view again, in turn: views a test compares, drawn side by side in time.
    @MainActor
    package func redraw() {
        forEach { $0.redraw() }
    }
}
