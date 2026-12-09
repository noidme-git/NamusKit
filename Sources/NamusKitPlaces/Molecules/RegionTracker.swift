import Foundation

/// Whether the device is inside one geofence, debounced: a new side counts once the system has reported it and not
/// gone back on it for the monitor's debounce, so a location that wanders over the edge and back isn't a crossing.
///
/// It decides only; the monitor keeps the time. When ``receive(_:at:)`` starts a new pending side, the monitor waits
/// out the debounce and then calls ``confirm(_:)`` with the generation it was given; a report in between that goes
/// back to the confirmed side drops the pending one, and its confirmation then finds nothing to confirm.
///
/// A tracker of a region the system kept watching while the app wasn't running counts the first crossing from the
/// side it started with at once (``Reception/settled(generation:)``): the system's own hysteresis has filtered it,
/// it's what woke the app, and the app may have only seconds before it's suspended again.
struct RegionTracker: Sendable {
    /// The side the device is on, as last confirmed: unknown until the first report has lasted, unless the app said
    /// what to assume.
    private(set) var confirmed: RegionState
    /// The side the system reports that hasn't lasted yet.
    private(set) var pending: Pending?
    private var lastGeneration = 0
    /// Whether the next crossing counts at once, without waiting for the debounce.
    private var countsNextCrossingAtOnce = false

    /// The side to compare the system's record with after a relaunch: the confirmed side, or, while the first side is
    /// still being learned, the one reported, which needn't last first since reaching it wasn't a crossing. Unknown
    /// before any.
    var baseline: RegionState {
        confirmed == .unknown ? (pending?.state ?? .unknown) : confirmed
    }

    /// A side reported and not yet confirmed.
    struct Pending: Sendable, Equatable {
        /// The side reported.
        var state: RegionState
        /// When the system first reported it.
        var date: Date
        /// Which pending side this is, so a confirmation for one already dropped finds nothing.
        var generation: Int
    }

    /// What a report did.
    enum Reception: Equatable {
        /// The system doesn't know the side: nothing changes.
        case ignored
        /// It's the confirmed side, with nothing pending: nothing changes.
        case unchanged
        /// It went back to the confirmed side before the pending one lasted: the pending one is dropped.
        case droppedFlicker
        /// It repeats the pending side: its debounce goes on from the first report.
        case alreadyPending
        /// It's a new side: confirm this generation once the debounce has passed.
        case pending(generation: Int)
        /// It's the first crossing from a side the system kept: confirm this generation now.
        case settled(generation: Int)
    }

    /// What a confirmation did.
    enum Confirmation: Equatable {
        /// The device crossed the edge: tell the app.
        case crossed(GeofenceMonitor.Crossing, date: Date)
        /// The first side known, with nothing assumed before it: not a crossing.
        case learned(RegionState)
        /// The pending side was dropped or replaced meanwhile: nothing changes.
        case stale
    }

    /// Starts tracking with `state` as the confirmed side, as the app assumes it.
    init(assuming state: RegionState) {
        confirmed = state
    }

    /// Starts tracking a region the system kept watching, with `state` as the confirmed side: the side the app was
    /// last told of, or the one the system kept. The first crossing from it counts at once.
    init(takenBackAt state: RegionState) {
        confirmed = state
        countsNextCrossingAtOnce = true
    }

    /// Takes the side the system reports, `state`, first seen at `date`.
    mutating func receive(_ state: RegionState, at date: Date) -> Reception {
        guard state != .unknown else { return .ignored }
        if state == confirmed {
            guard pending != nil else { return .unchanged }
            pending = nil
            return .droppedFlicker
        }
        if pending?.state == state {
            return .alreadyPending
        }
        lastGeneration += 1
        pending = Pending(state: state, date: date, generation: lastGeneration)
        if countsNextCrossingAtOnce, confirmed != .unknown {
            countsNextCrossingAtOnce = false
            return .settled(generation: lastGeneration)
        }
        return .pending(generation: lastGeneration)
    }

    /// Confirms the pending side of `generation`, once it has lasted the debounce.
    mutating func confirm(_ generation: Int) -> Confirmation {
        guard let pending, pending.generation == generation else { return .stale }
        self.pending = nil
        let previous = confirmed
        confirmed = pending.state
        switch (previous, pending.state) {
        case (.unknown, let state):
            return .learned(state)
        case (_, .inside):
            return .crossed(.entered, date: pending.date)
        case (_, .outside):
            return .crossed(.exited, date: pending.date)
        case (_, .unknown):
            // ``receive(_:at:)`` never makes an unknown side pending.
            return .stale
        }
    }
}
