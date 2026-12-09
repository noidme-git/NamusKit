import Foundation

extension LocationShare {
    /// When a share sends an update: often enough to follow the person, and seldom enough to spare the battery and the
    /// network.
    ///
    /// An update goes when the person has moved more than ``minimumDistance`` since the last one, but no sooner than
    /// ``minimumInterval`` after it; a move within the interval waits for it to pass, and only the latest location goes.
    /// When the person hasn't moved, the last location goes again every ``heartbeatInterval``, so the other side knows
    /// the share is still on. Locations older than ``maximumLocationAge`` are left out: the system's first location can
    /// be one it kept from long ago.
    public struct Policy: Sendable, Hashable {
        /// The shortest time between two updates. 30 seconds by default.
        public var minimumInterval: Duration
        /// How far the person moves, after their location is coarsened to the share's precision, before an update goes.
        /// 25 metres by default.
        public var minimumDistance: Distance
        /// The longest time between two updates while the share is on, however still the person is. 5 minutes by
        /// default.
        public var heartbeatInterval: Duration
        /// The oldest a location may be, by its date, to be shared. 2 minutes by default.
        public var maximumLocationAge: Duration
        /// How long a share waits, as it starts, for a location to send first. 15 seconds by default.
        public var firstLocationTimeout: Duration

        /// Creates a policy.
        ///
        /// - Parameters:
        ///   - minimumInterval: The shortest time between two updates.
        ///   - minimumDistance: How far the person moves before an update goes.
        ///   - heartbeatInterval: The longest time between two updates.
        ///   - maximumLocationAge: The oldest a location may be to be shared.
        ///   - firstLocationTimeout: How long a share waits for its first location.
        public init(
            minimumInterval: Duration = .seconds(30),
            minimumDistance: Distance = .meters(25),
            heartbeatInterval: Duration = .seconds(5 * 60),
            maximumLocationAge: Duration = .seconds(2 * 60),
            firstLocationTimeout: Duration = .seconds(15)
        ) {
            self.minimumInterval = minimumInterval
            self.minimumDistance = minimumDistance
            self.heartbeatInterval = heartbeatInterval
            self.maximumLocationAge = maximumLocationAge
            self.firstLocationTimeout = firstLocationTimeout
        }

        /// The policy the kit's shares use unless told otherwise.
        public static let standard = Policy()

        /// What to do with a new location, given the last one sent.
        enum Step: Equatable {
            /// Send it now.
            case send
            /// It moved, but too soon after the last update: send the latest location once the clock reads this.
            case wait(until: Duration)
            /// It hasn't moved far enough to send.
            case skip
        }

        /// Whether `location` is recent enough to share at `now`.
        func isFresh(_ location: Location, now: Date) -> Bool {
            now.timeIntervalSince(location.date) <= maximumLocationAge.timeInterval
        }

        /// What to do with `candidate`, a coarsened location, when `lastSent` went at the stopwatch reading
        /// `lastSentAt` and the stopwatch now reads `now`.
        func step(for candidate: Location, lastSent: Location, lastSentAt: Duration, now: Duration) -> Step {
            guard candidate.coordinate.distance(to: lastSent.coordinate) > minimumDistance else { return .skip }
            let earliest = lastSentAt + minimumInterval
            return now >= earliest ? .send : .wait(until: earliest)
        }
    }
}

extension Duration {
    /// The duration in seconds, to move a `Date` by.
    var timeInterval: TimeInterval {
        let parts = components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }
}
