import Foundation

extension LocationShare {
    /// What a share sends: a location while it's on, and once, when it ends, the end.
    ///
    /// Updates are numbered from the share's first sequence number, one more for each, the end included, so the
    /// receiving side can drop one that arrives after a newer one. Each carries the date the share ends by itself, so
    /// the receiving side can stop showing it then even if the end never arrives.
    public struct Update: Sendable, Hashable, Codable {
        /// The update's place in the share: one more than the update before it.
        public var sequence: Int
        /// What the update says.
        public var content: Content
        /// When the share ends by itself.
        public var endDate: Date
        /// When the share made the update. The location in it may be older, as when the device hasn't moved.
        public var date: Date

        /// Creates an update.
        ///
        /// - Parameters:
        ///   - sequence: The update's place in the share.
        ///   - content: What the update says.
        ///   - endDate: When the share ends by itself.
        ///   - date: When the share made the update.
        public init(sequence: Int, content: Content, endDate: Date, date: Date) {
            self.sequence = sequence
            self.content = content
            self.endDate = endDate
            self.date = date
        }

        /// What an update says.
        public enum Content: Sendable, Hashable, Codable {
            /// Where the person is, as precise as the share's precision allows.
            case location(Location)
            /// The share is over, and why.
            case ended(EndReason)
        }
    }

    /// Why a share ended.
    public enum EndReason: String, Sendable, Hashable, CaseIterable, Codable {
        /// Its time ran out.
        case expired
        /// The app stopped it, as when the person tapped Stop Sharing.
        case stopped
        /// The person stopped letting the app have their location.
        case permissionRevoked
        /// The system stopped giving locations for good.
        case locationUnavailable
    }

    /// Where a share is in its life.
    public enum State: Sendable, Hashable {
        /// Made, and not started; or a start failed, and it can start again.
        case ready
        /// Waiting for the permission, the first location and the first update to go.
        case starting
        /// Sending updates.
        case sharing
        /// Over, and why. A share that ended doesn't start again: make a new one.
        case ended(EndReason)
    }
}

/// Sends a share's updates to the people it's for: the app's own way of reaching them, such as its messaging.
///
/// A ``LocationShare`` never sends over a network itself; it hands each update to its sender, one at a time and in
/// order, and waits for it to return before handing over the next.
///
/// ```swift
/// struct ChatLocationSender: LocationSender {
///     let chat: Chat
///     func send(_ update: LocationShare.Update) async throws {
///         try await chat.sendControl(try JSONEncoder().encode(update))
///     }
/// }
/// ```
public protocol LocationSender: Sendable {
    /// Sends `update`.
    ///
    /// - Throws: When the update couldn't go. A share that hasn't started yet doesn't start; one that's on logs it and
    ///   goes on, as its next update replaces this one.
    func send(_ update: LocationShare.Update) async throws
}
