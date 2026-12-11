import NamusKitCore
import SwiftUI

/// The clock the kit's views time their waits on, such as how long a toast stays, how long a copy button shows its
/// checkmark, or how long an image took to load: the system's continuous clock, or a test's.
///
/// The one place the kit's views get a clock, so a test moves their time by hand, as it does for the kits below. A
/// view reads it from the environment where it starts a wait, never in its `body`:
///
/// ```swift
/// @Environment(\.viewClock) private var clock
///
/// .task(id: copies) {
///     if await CopyableTextLook.settles(stopwatch: clock.stopwatch()) { isShowingCopied = false }
/// }
/// ```
struct ViewClock: Sendable {
    private let start: @Sendable () -> Stopwatch

    /// A view clock that times on `clock`.
    init(_ clock: some Clock<Duration>) {
        start = { Stopwatch(clock) }
    }

    /// A stopwatch that starts now.
    func stopwatch() -> Stopwatch {
        start()
    }

    /// The system's continuous clock, which keeps time while the device sleeps.
    static let continuous = ViewClock(ContinuousClock())
}

extension EnvironmentValues {
    /// The clock the views below time their waits on: the system's, unless a test puts its own.
    @Entry var viewClock = ViewClock.continuous
}
