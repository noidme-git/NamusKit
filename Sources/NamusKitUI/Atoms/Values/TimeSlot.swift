import SwiftUI

/// A window of time that can be booked: a delivery slot, a pickup time, an appointment.
///
/// The app decides which windows there are, how full each is and what each costs; the kit shows them and lets the
/// person choose one that isn't full. It never makes up scarcity: a window is limited only when the app says so, in
/// its own words.
///
/// ```swift
/// TimeSlot(id: "sat-am", interval: DateInterval(start: nine, end: noon), availability: .limited(Text("2 left")))
/// ```
public struct TimeSlot: Sendable, Equatable, Identifiable {
    /// Whether a window can still be booked.
    public enum Availability: Sendable, Equatable {
        /// Open to book.
        case available
        /// Open, with the app's words on how little is left.
        case limited(Text)
        /// Fully booked.
        case full
    }

    /// The window's identifier. The kit's logs write it only redacted.
    public var id: String
    /// When the window starts and ends.
    public var interval: DateInterval
    /// Whether it can still be booked.
    public var availability: Availability
    /// What it costs; zero for free, and nil when the app has no fee to show.
    public var fee: Price?

    /// Creates a bookable window.
    ///
    /// - Parameters:
    ///   - id: The window's identifier.
    ///   - interval: When it starts and ends.
    ///   - availability: Whether it can still be booked; open by default.
    ///   - fee: What it costs; none by default.
    public init(id: String, interval: DateInterval, availability: Availability = .available, fee: Price? = nil) {
        self.id = id
        self.interval = interval
        self.availability = availability
        self.fee = fee
    }

    /// Whether the person can choose it: when it isn't full.
    var isBookable: Bool {
        availability != .full
    }
}
