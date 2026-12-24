/// Lets the main actor run the work a drawing left queued on it, such as a template's request for more, before a test
/// looks at what it did: everything here runs on the main actor, so a bounded number of turns runs it all, with no
/// clock and no sleep.
@MainActor
package func settle() async {
    for _ in 0..<20 {
        await Task.yield()
    }
}

/// Draws `drawn` again until `isDone`, letting the main actor run what the last action scheduled first, such as
/// a row's task performing the action a person chose: at most 20 turns, so a change that never comes fails the
/// test rather than holding it.
@MainActor
package func settle(_ drawn: DrawnAccessibility, until isDone: () -> Bool) async {
    for _ in 0..<20 where !isDone() {
        await Task.yield()
        drawn.redraw()
    }
}
