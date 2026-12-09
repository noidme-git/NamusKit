import Foundation
import NamusKitCore
import NamusKitTesting
import Synchronization
@testable import NamusKitPlaces

/// A sender that keeps every update it's given, fails while a test says so, and lets a test wait for a number of
/// updates.
final class RecordingSender: LocationSender {
    /// Why a send failed.
    enum Failure: Error {
        case offline
    }

    private struct State {
        var updates: [LocationShare.Update] = []
        var isFailing = false
        var waiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []
    }

    private let state = Mutex(State())

    /// Every update given, in order, those that failed too.
    var updates: [LocationShare.Update] {
        state.withLock { $0.updates }
    }

    /// The locations among the updates, in order.
    var locations: [Location] {
        updates.compactMap { update in
            if case .location(let location) = update.content { location } else { nil }
        }
    }

    /// Whether sends fail now.
    var isFailing: Bool {
        get { state.withLock { $0.isFailing } }
        set { state.withLock { $0.isFailing = newValue } }
    }

    func send(_ update: LocationShare.Update) async throws {
        let (ready, isFailing) = state.withLock { state in
            state.updates.append(update)
            let count = state.updates.count
            let ready = state.waiters.filter { $0.count <= count }.map(\.continuation)
            state.waiters.removeAll { $0.count <= count }
            return (ready, state.isFailing)
        }
        ready.forEach { $0.resume() }
        if isFailing {
            throw Failure.offline
        }
    }

    /// Returns once at least `count` updates have been given.
    func waitForUpdates(count: Int) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let isWaiting = state.withLock { state in
                guard state.updates.count < count else { return false }
                state.waiters.append((count, continuation))
                return true
            }
            if !isWaiting {
                continuation.resume()
            }
        }
    }
}

/// A sender that holds each update until the test lets it go, to show that updates go one at a time. It doesn't
/// answer to cancellation: a held update waits for the test whatever the share does.
final class GatedSender: LocationSender {
    private struct State {
        var updates: [LocationShare.Update] = []
        var started: [Int] = []
        var finished: [Int] = []
        var gates: [CheckedContinuation<Void, Never>] = []
        var startWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []
    }

    private let state = Mutex(State())

    /// The sequence numbers of the sends that have begun, in order.
    var started: [Int] {
        state.withLock { $0.started }
    }

    /// The updates whose sends have begun, in order.
    var updates: [LocationShare.Update] {
        state.withLock { $0.updates }
    }

    /// The sequence numbers of the sends that have returned, in order.
    var finished: [Int] {
        state.withLock { $0.finished }
    }

    func send(_ update: LocationShare.Update) async throws {
        await withCheckedContinuation { (gate: CheckedContinuation<Void, Never>) in
            let ready = state.withLock { state in
                state.updates.append(update)
                state.started.append(update.sequence)
                state.gates.append(gate)
                let count = state.started.count
                let ready = state.startWaiters.filter { $0.count <= count }.map(\.continuation)
                state.startWaiters.removeAll { $0.count <= count }
                return ready
            }
            ready.forEach { $0.resume() }
        }
        state.withLock { $0.finished.append(update.sequence) }
    }

    /// Lets the oldest held send return.
    func releaseOne() {
        let gate = state.withLock { $0.gates.isEmpty ? nil : $0.gates.removeFirst() }
        gate?.resume()
    }

    /// Returns once at least `count` sends have begun.
    func waitForStarts(count: Int) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let isWaiting = state.withLock { state in
                guard state.started.count < count else { return false }
                state.startWaiters.append((count, continuation))
                return true
            }
            if !isWaiting {
                continuation.resume()
            }
        }
    }
}

/// A sender that returns at once for the updates before the sequence number `hangingFrom`, and holds each later
/// location until its task is cancelled, as a sender with no time limit of its own does on a network that has gone.
final class HangingSender: LocationSender {
    private struct State {
        var updates: [LocationShare.Update] = []
        var cancelled: [Int] = []
        var hanging: CheckedContinuation<Void, Never>?
        var waiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []
    }

    private let hangingFrom: Int
    private let state = Mutex(State())

    init(hangingFrom: Int) {
        self.hangingFrom = hangingFrom
    }

    /// Every update given, in order.
    var updates: [LocationShare.Update] {
        state.withLock { $0.updates }
    }

    /// The sequence numbers of the updates whose sends were cancelled.
    var cancelled: [Int] {
        state.withLock { $0.cancelled }
    }

    func send(_ update: LocationShare.Update) async throws {
        let ready = state.withLock { state in
            state.updates.append(update)
            let count = state.updates.count
            let ready = state.waiters.filter { $0.count <= count }.map(\.continuation)
            state.waiters.removeAll { $0.count <= count }
            return ready
        }
        ready.forEach { $0.resume() }
        guard update.sequence >= hangingFrom, case .location = update.content else { return }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let isCancelled = state.withLock { state in
                    guard !Task.isCancelled else { return true }
                    state.hanging = continuation
                    return false
                }
                if isCancelled {
                    continuation.resume()
                }
            }
        } onCancel: {
            state.withLock { state in
                defer { state.hanging = nil }
                return state.hanging
            }?.resume()
        }
        state.withLock { $0.cancelled.append(update.sequence) }
        throw CancellationError()
    }

    /// Returns once at least `count` updates have been given.
    func waitForUpdates(count: Int) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let isWaiting = state.withLock { state in
                guard state.updates.count < count else { return false }
                state.waiters.append((count, continuation))
                return true
            }
            if !isWaiting {
                continuation.resume()
            }
        }
    }
}

/// A share whose sender holds each update until the test lets it go, with its source and clock.
struct GatedShareHarness {
    let clock = ManualClock(startDate: testStartDate)
    let source = ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.whileInUse)))
    let sender = GatedSender()
    let share: LocationShare

    init(log: Log = .disabled) {
        let clock = clock
        share = LocationShare(
            duration: .seconds(3_600),
            precision: .exact,
            source: source,
            sender: sender,
            clock: clock,
            now: { clock.date },
            log: log
        )
    }

    /// A location `north` metres north of the station, dated now.
    func here(north: Double = 0) -> Location {
        location(Places.station.moved(north: north), at: clock.date)
    }

    /// Starts the share with the device at the station, letting its first update go.
    func start() async throws {
        source.report(here())
        let starting = Task { try await share.start() }
        await sender.waitForStarts(count: 1)
        sender.releaseOne()
        try await starting.value
        // The end and the heartbeat timers.
        await clock.waitForSleepers(count: 2)
    }
}

/// A share, its source, sender and clock, wired the way the tests use them.
struct ShareHarness {
    let clock = ManualClock(startDate: testStartDate)
    let source: ScriptedLocationSource
    let sender = RecordingSender()
    let share: LocationShare

    init(
        duration: Duration = .seconds(3_600),
        precision: LocationPrecision = .exact,
        authorization: LocationAuthorization = LocationAuthorization(access: .granted(.whileInUse)),
        log: Log = .disabled
    ) {
        source = ScriptedLocationSource(authorization: authorization)
        let clock = clock
        share = LocationShare(
            duration: duration,
            precision: precision,
            source: source,
            sender: sender,
            clock: clock,
            now: { clock.date },
            log: log
        )
    }

    /// The date `offset` after the clock's start.
    func date(after offset: Duration) -> Date {
        testStartDate.addingTimeInterval(offset.timeInterval)
    }

    /// A location `north` metres north of the station, dated now.
    func here(north: Double = 0, accuracy: Double = 10) -> Location {
        location(Places.station.moved(north: north), accuracy: accuracy, at: clock.date)
    }

    /// Starts the share with the device at `first`.
    func start(at first: Location? = nil) async throws {
        source.report(first ?? here())
        try await share.start()
        // The end and the heartbeat timers.
        await clock.waitForSleepers(count: 2)
    }

    /// Moves the clock on by `duration`, once the share has handled what was reported.
    func advance(by duration: Duration) async {
        await source.waitUntilHandled()
        clock.advance(by: duration)
    }
}

/// The regions `source` watches, without their sides.
func circles(watchedBy source: ScriptedLocationSource) async -> [String: Region] {
    await source.monitoredRegions.mapValues(\.region)
}
