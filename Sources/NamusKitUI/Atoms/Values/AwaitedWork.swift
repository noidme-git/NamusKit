import SwiftUI

/// What the kit's views make of the app's async work they await, such as checking a code, trying a load again, or
/// loading an image: whether it ended because the view stopped waiting for it; and how an action a person started,
/// such as placing a bid, applying a code or blocking someone, runs, and how the view hears how it ended.
///
/// The one owner of those rules, so a view that goes away mid-check, or a row that scrolls off mid-load, never writes a
/// failure or announces one, whatever the work makes of being cancelled; and every person's action lives the same
/// way: it runs to its end, and only a view that's still there tells how it went.
enum AwaitedWork {
    /// Whether `error` ended the work because the task awaiting it was cancelled, as when the view went away or asked
    /// for other work: `CancellationError`, or any error thrown once the task is cancelled, such as a URL session's
    /// `URLError.cancelled`. Such an ending is never a failure: there's no one to tell. Read it where the error is
    /// caught, in the task that awaited the work.
    static func wasCancelled(_ error: any Error) -> Bool {
        error is CancellationError || Task.isCancelled
    }

    /// How the app's work on a person's action ended.
    enum Ending: Sendable {
        /// It went through.
        case went
        /// It failed: the view says so, and lets the person try again.
        case failed
        /// The app cancelled its own work (``wasCancelled(_:)``): no failure, and the view says nothing of it.
        case cancelled
    }

    /// How `perform`, the app's work on a person's action, ended: an error is given to `failed`, for the view to
    /// write, unless the app cancelled the work, which writes nothing.
    @MainActor
    static func ending(
        of perform: @MainActor () async throws -> Void,
        failed: (any Error) -> Void
    ) async -> Ending {
        do {
            try await perform()
            return .went
        } catch {
            guard !wasCancelled(error) else { return .cancelled }
            failed(error)
            return .failed
        }
    }

    /// Starts a person's `action`, such as placing a bid or blocking someone, at once, in a task of its own, and
    /// returns it, for the view to keep in its state and hear how it ended through `onOutcome(of:perform:)`.
    ///
    /// No view cancels it: the app's work runs to its end, and `action` writes how it went, whether the view stays,
    /// goes or comes back, so a view that goes mid-action never cuts the app's work short, and one that comes back
    /// never runs it twice. Only the app ends it sooner, by throwing `CancellationError` from its own work, which isn't
    /// a failure. What the view tells of it, announcements, haptics and what it shows, waits for
    /// `onOutcome(of:perform:)`.
    @MainActor
    static func start<Outcome: Sendable>(
        _ action: @escaping @MainActor () async -> Outcome
    ) -> Task<Outcome, Never> {
        Task.immediate { @MainActor in
            await action()
        }
    }
}

extension View {
    /// Tells `perform` how the person's action in `running`, started by ``AwaitedWork/start(_:)``, ended, once it
    /// has, then clears `running`; only while this view is there. A view that went tells nothing, and one that comes
    /// back with its state, as a row scrolled back, tells it then: so how an action went is told once, where the person
    /// is, never over another screen.
    func onOutcome<Outcome: Sendable>(
        of running: Binding<Task<Outcome, Never>?>,
        perform: @escaping @MainActor (Outcome) -> Void
    ) -> some View {
        modifier(ActionOutcome(running: running, perform: perform))
    }
}

/// Tells a view how a person's action ended, while the view is there: what `onOutcome(of:perform:)` adds.
private struct ActionOutcome<Outcome: Sendable>: ViewModifier {
    /// The person's action under way, or ended and not yet told; nil once told.
    @Binding var running: Task<Outcome, Never>?
    /// What the view does with how it ended.
    let perform: @MainActor (Outcome) -> Void

    func body(content: Content) -> some View {
        content.task(id: running) {
            guard let action = running else { return }
            let outcome = await action.value
            // The view went while it ran: it tells nothing, unless it comes back, when this runs again.
            guard !Task.isCancelled else { return }
            running = nil
            perform(outcome)
        }
    }
}
