import Foundation
import NamusKitPlaces
import SwiftUI

/// One live location the person shares with one recipient, as a sharing screen shows it: who it's for, until when,
/// where it is in its life, and who has viewed it.
///
/// A ``LiveLocationModel`` keeps one for each recipient it shares with, and keeps an ended one in its list for as long
/// as its ``SharingStopPolicy`` says, so the screen can say why it ended. Show the time left ticking with NamusKitUI's
/// `CountdownText(until: share.endDate, …)`, or as words that don't tick with ``timeLeftText(at:)``.
public struct LiveShare: Sendable, Hashable, Identifiable {
    /// The share's identifier: the same for all its updates, extensions included. Logs write it only redacted.
    public var id: UUID
    /// Who it's for: the identifier of a person or a chat, as the app gave it. Logs write it only redacted.
    public var recipient: String
    /// How precise the shared locations are.
    public var precision: LocationPrecision
    /// When the person started it.
    public var startDate: Date
    /// When it ends by itself; later after each extension.
    public var endDate: Date
    /// Where it is in its life.
    public var phase: Phase
    /// The people who viewed it, the most recent first, each once.
    public var viewers: [Viewer]

    /// Creates a share's summary, as a model makes it, or a preview.
    ///
    /// - Parameters:
    ///   - id: The share's identifier.
    ///   - recipient: Who it's for.
    ///   - precision: How precise the shared locations are.
    ///   - startDate: When the person started it.
    ///   - endDate: When it ends by itself.
    ///   - phase: Where it is in its life; starting by default.
    ///   - viewers: Who viewed it, the most recent first; nobody by default.
    public init(
        id: UUID,
        recipient: String,
        precision: LocationPrecision,
        startDate: Date,
        endDate: Date,
        phase: Phase = .starting,
        viewers: [Viewer] = []
    ) {
        self.id = id
        self.recipient = recipient
        self.precision = precision
        self.startDate = startDate
        self.endDate = endDate
        self.phase = phase
        self.viewers = viewers
    }

    /// Whether it's starting or sharing: not ended.
    public var isActive: Bool {
        if case .ended = phase { false } else { true }
    }

    /// The time left at `now`, rounded up to a whole minute, so it never reads as over while some is left; zero once
    /// it has ended or its end date has passed.
    public func timeLeft(at now: Date) -> Duration {
        guard isActive else { return .zero }
        let seconds = endDate.timeIntervalSince(now)
        guard seconds > 0 else { return .zero }
        return .seconds((seconds / 60).rounded(.up) * 60)
    }

    /// The time left at `now` in words that don't tick, such as "45 min left" or "1 hr, 30 min left"; nil once there's
    /// none.
    public func timeLeftText(at now: Date) -> Text? {
        let left = timeLeft(at: now)
        return left > .zero ? Words.timeLeft(left) : nil
    }

    /// Where a share is in its life.
    public enum Phase: Sendable, Hashable {
        /// Waiting for the permission and the first location, and for the first update to go.
        case starting
        /// Sending updates.
        case sharing
        /// Over, and why.
        case ended(EndReason)

        /// What a sharing screen says about it: "Starting live location…", "Sharing live location", or the end's
        /// words (``EndReason/title``).
        public var title: Text {
            switch self {
            case .starting: Words.starting
            case .sharing: Words.sharing
            case .ended(let reason): reason.title
            }
        }
    }

    /// Why a share ended.
    public enum EndReason: Sendable, Hashable {
        /// Its time ran out.
        case expired
        /// The person stopped it.
        case stopped
        /// The person stopped letting the app have their location.
        case authorizationRevoked
        /// The system stopped giving locations.
        case locationUnavailable
        /// The model stopped it as Low Power Mode came on, or found Low Power Mode on as it carried the share on after
        /// a relaunch, as its stop policy says.
        case lowPowerMode
        /// It couldn't carry on, as when an extension or a relaunch couldn't send its first update; the error says
        /// why.
        case failed(PlacesUIError)

        /// The end as a share's own words have it.
        init(_ reason: LocationShare.EndReason) {
            switch reason {
            case .expired: self = .expired
            case .stopped: self = .stopped
            case .authorizationRevoked: self = .authorizationRevoked
            case .locationUnavailable: self = .locationUnavailable
            }
        }

        /// The end of a share that couldn't carry on for `failure`: the person's permission or the device's location
        /// when that's the cause, so the screen says which; stopped when the person or the app stopped it meanwhile;
        /// and failed otherwise.
        init(failure: PlacesUIError) {
            switch failure {
            case .notAuthorized: self = .authorizationRevoked
            case .locationUnavailable: self = .locationUnavailable
            case .cancelled: self = .stopped
            case .lowPowerMode: self = .lowPowerMode
            default: self = .failed(failure)
            }
        }

        /// The reason the recipient is told, in the words a share's update has: Low Power Mode and a failure are the
        /// app stopping the share.
        var sharedReason: LocationShare.EndReason {
            switch self {
            case .expired: .expired
            case .stopped, .lowPowerMode, .failed: .stopped
            case .authorizationRevoked: .authorizationRevoked
            case .locationUnavailable: .locationUnavailable
            }
        }

        /// What a sharing screen says about it, such as "Live location ended" or "Stopped to save battery".
        public var title: Text {
            Words.ended(self)
        }

        /// The reason's name for logs.
        var logName: String {
            switch self {
            case .expired: "expired"
            case .stopped: "stopped"
            case .authorizationRevoked: "authorizationRevoked"
            case .locationUnavailable: "locationUnavailable"
            case .lowPowerMode: "lowPowerMode"
            case .failed(let error): "failed (\(error.logDescription))"
            }
        }
    }

    /// Someone who viewed a share, and when they last did.
    public struct Viewer: Sendable, Hashable, Identifiable {
        /// Who: the identifier of a person, as the app gave it. Logs write it only redacted.
        public var id: String
        /// When they last viewed it.
        public var lastViewed: Date

        /// Creates a viewer.
        ///
        /// - Parameters:
        ///   - id: Who viewed it.
        ///   - lastViewed: When they last did.
        public init(id: String, lastViewed: Date) {
            self.id = id
            self.lastViewed = lastViewed
        }
    }
}

extension LiveShare.Phase {
    /// The phase's name for logs.
    var logName: String {
        switch self {
        case .starting: "starting"
        case .sharing: "sharing"
        case .ended(let reason): "ended (\(reason.logName))"
        }
    }
}
