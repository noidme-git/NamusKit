// The waits of the kit's drawn tests. They count turns of the main actor rather than end at a suite's time limit, as
// NamusKitCoreTesting's waits do: in a full run of the kit's tests a test on the main actor waits its turn behind every
// other test's drawing, for minutes at times, so the drawn tests take no time limit. A turn there is no measure of
// time, though: each turn runs every job queued on the main actor before it, so a drawing's own work takes the same
// few turns however busy the machine is, and work it hands off the main actor, such as an app's image loader, comes
// back a few turns later. So a wait for something that must happen ends once it holds and gives it far more turns than
// it needs, and a test waiting for a chain of such work, such as frames loaded one after another, waits for each.

/// The turns of the main actor the waits here give a drawing's work.
private enum DrawnTurns {
    /// The drawn settle window: the turns a wait that something doesn't happen takes, all of them. A drawing's work,
    /// such as a task the view starts or the update a change of its state asks for, takes a few.
    static let window = 20

    /// The most turns a wait for something that must happen takes: far more than it needs, as it ends once it holds.
    static let untilDone = 200
}

/// Lets the main actor run the work a drawing left queued on it, such as a template's request for more, for the drawn
/// settle window, before a test looks at what it did or checks that something didn't happen. No clock and no sleep.
@MainActor
package func settle() async {
    for _ in 0..<DrawnTurns.window {
        await Task.yield()
    }
}

/// Lets the main actor run until `isDone`, such as until a task the view started has heard a change, without drawing:
/// at most 200 turns, so a change that never comes fails the test rather than holding it.
@MainActor
package func settle(until isDone: () -> Bool) async {
    for _ in 0..<DrawnTurns.untilDone {
        guard !isDone() else { return }
        await Task.yield()
    }
}

/// Draws `drawn` again after each turn of the drawn settle window, as a screen's next updates would, for a check that
/// a change didn't come once the main actor ran what the last one scheduled.
@MainActor
package func settle(_ drawn: some Redrawable) async {
    for _ in 0..<DrawnTurns.window {
        await Task.yield()
        drawn.redraw()
    }
}

/// Draws `drawn` again until `isDone`, letting the main actor run what the last action scheduled first, such as
/// a row's task performing the action a person chose or an image's load: at most 200 turns, so a change that never
/// comes fails the test rather than holding it. Several views, such as two a test compares, are each drawn in turn.
@MainActor
package func settle(_ drawn: some Redrawable, until isDone: () -> Bool) async {
    for _ in 0..<DrawnTurns.untilDone {
        guard !isDone() else { return }
        await Task.yield()
        drawn.redraw()
    }
}
