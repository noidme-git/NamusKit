import Foundation

extension LocationShare {
    /// What a share sends: a location while it's on, and once, when it ends, the end.
    ///
    /// Updates are numbered from the share's first sequence number, one more for each, the end included, so the
    /// receiving side can drop one that arrives after a newer one. Each carries the date the share ends by itself, so
    /// the receiving side can stop showing it then even if the end never arrives.
    ///
    /// An update encodes to a flat, versioned form that any platform can read, whatever the encoder's settings
    /// (``formatVersion``): see `LocationShare+UpdateCoding.swift`.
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
    }

    /// What a share's update says.
    public enum Content: Sendable, Hashable {
        /// Where the person is, as precise as the share's precision allows.
        case location(Location)
        /// The share is over, and why.
        case ended(EndReason)
    }

    /// Why a share ended.
    public enum EndReason: String, Sendable, Hashable, CaseIterable, Codable {
        /// Its time ran out.
        case expired
        /// The app stopped it, as when the person tapped Stop Sharing.
        case stopped
        /// The person stopped letting the app have their location.
        case authorizationRevoked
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
