import NamusKitCore
import SwiftUI

/// What a view that shows something writes to the log as it appears, changes and goes: a summary of what it shows,
/// never the words the app gave it.
///
/// A view writes these through `logsShowing(_:as:)`, the one place they're written from, and adds events of its own,
/// such as a banner's `closed()`.
package protocol ShowingEvents {
    /// What the log may say about what the view shows, such as its tone and which parts it has.
    associatedtype Summary: Equatable

    /// Events written to `log`, under the view's category.
    init(log: Log)

    /// The view appeared, showing `summary`.
    func appeared(_ summary: Summary)

    /// What the view shows changed to `summary` while it showed.
    func changed(_ summary: Summary)

    /// The view went: hidden by the app, closed, or gone with its screen.
    func disappeared()
}

extension View {
    /// Writes to the log, through `events`, when this view appears showing `summary`, when `summary` changes while it
    /// shows, and when it goes.
    package func logsShowing<Events: ShowingEvents>(_ summary: Events.Summary, as events: Events.Type) -> some View {
        modifier(ShowingLog<Events>(summary: summary))
    }
}

/// Writes to the log, from the environment, when a view shows, when what it shows changes, and when it goes.
private struct ShowingLog<Events: ShowingEvents>: ViewModifier {
    let summary: Events.Summary

    @EnvironmentLog private var log

    func body(content: Content) -> some View {
        content
            .onAppear {
                Events(log: log).appeared(summary)
            }
            .onChange(of: summary) { _, summary in
                Events(log: log).changed(summary)
            }
            .onDisappear {
                Events(log: log).disappeared()
            }
    }
}
