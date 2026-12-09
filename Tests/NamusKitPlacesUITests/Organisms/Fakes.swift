import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting
import Synchronization
@testable import NamusKitPlacesUI

/// A delivery that keeps what it's handed, and fails as the test says.
final class RecordingDelivery: LocationShareDelivery {
    struct Sent: Sendable, Equatable {
        let update: LocationShare.Update
        let share: UUID
        let recipient: String

        var isEnd: Bool {
            if case .ended = update.content { true } else { false }
        }

        var endReason: LocationShare.EndReason? {
            if case .ended(let reason) = update.content { reason } else { nil }
        }
    }

    struct Failure: Error {}

    private struct State {
        var sent: [Sent] = []
        var failingRecipients: Set<String> = []
        var failsFromSequence: Int?
    }

    private let state = Mutex(State())

    /// What was handed over and didn't fail, in order.
    var sent: [Sent] {
        state.withLock { $0.sent }
    }

    /// What went to `recipient`.
    func sent(to recipient: String) -> [Sent] {
        sent.filter { $0.recipient == recipient }
    }

    /// Fails every update to `recipient` from now on.
    func fail(for recipient: String) {
        state.withLock { _ = $0.failingRecipients.insert(recipient) }
    }

    /// Fails every location update numbered `sequence` or later; ends still go.
    func failLocations(fromSequence sequence: Int) {
        state.withLock { $0.failsFromSequence = sequence }
    }

    func send(_ update: LocationShare.Update, in share: LiveShare.ID, to recipient: String) async throws {
        try state.withLock { state in
            let isLocation = if case .location = update.content { true } else { false }
            if state.failingRecipients.contains(recipient) {
                throw Failure()
            }
            if isLocation, let from = state.failsFromSequence, update.sequence >= from {
                throw Failure()
            }
            state.sent.append(Sent(update: update, share: share, recipient: recipient))
        }
    }
}

/// A search that answers from a table, and can hold an answer back until the test lets it go.
final class ScriptedPlaceSearch: PlaceSearch {
    struct Request: Sendable, Equatable {
        let query: String
        let location: Location?
    }

    struct Failure: Error {}

    private struct State {
        var results: [String: [Place]] = [:]
        var requests: [Request] = []
        var isFailing = false
        var held: Set<String> = []
        var waiting: [String: [CheckedContinuation<Void, Never>]] = [:]
    }

    private let state = Mutex(State())

    init(_ results: [String: [Place]] = [:]) {
        state.withLock { $0.results = results }
    }

    /// Every search made, in order.
    var requests: [Request] {
        state.withLock { $0.requests }
    }

    func setResults(_ places: [Place], for query: String) {
        state.withLock { $0.results[query] = places }
    }

    func setFailing(_ isFailing: Bool) {
        state.withLock { $0.isFailing = isFailing }
    }

    /// Holds back the answer for `query` until ``release(_:)``.
    func hold(_ query: String) {
        state.withLock { _ = $0.held.insert(query) }
    }

    func release(_ query: String) {
        let waiting = state.withLock { state in
            state.held.remove(query)
            return state.waiting.removeValue(forKey: query) ?? []
        }
        for continuation in waiting {
            continuation.resume()
        }
    }

    func places(matching query: String, near location: Location?) async throws -> [Place] {
        await withCheckedContinuation { continuation in
            let isHeld = state.withLock { state in
                state.requests.append(Request(query: query, location: location))
                guard state.held.contains(query) else { return false }
                state.waiting[query, default: []].append(continuation)
                return true
            }
            if !isHeld {
                continuation.resume()
            }
        }
        return try state.withLock { state in
            if state.isFailing {
                throw Failure()
            }
            return state.results[query] ?? []
        }
    }
}

/// Everything a model test needs: a clock moved by hand, a scripted source, a log over an in-memory sink, and a
/// key-value store.
@MainActor
struct World {
    let clock = ManualClock()
    let sink = InMemoryLogSink()
    let redactor = Redactor()
    let source: ScriptedLocationSource
    let store = InMemoryKeyValueStore()
    let delivery = RecordingDelivery()

    init(authorization: LocationAuthorization = granted, answer: LocationAuthorization = granted) {
        source = ScriptedLocationSource(authorization: authorization, answer: answer)
    }

    var log: Log {
        let clock = clock
        return Log(category: "test", sink: sink, minimumLevel: .debug, redactor: redactor, now: { clock.date })
    }

    var now: @Sendable () -> Date {
        let clock = clock
        return { clock.date }
    }

    /// Reports that the device is at `coordinate` now.
    func report(_ coordinate: Coordinate, accuracy: Distance = .meters(10)) {
        source.report(location(coordinate, accuracy: accuracy, at: clock.date))
    }

    func picker(
        search: ScriptedPlaceSearch,
        precision: LocationPrecision = .district,
        searchDelay: Duration = .milliseconds(300)
    ) -> PlacePickerModel {
        PlacePickerModel(
            source: source,
            search: search,
            precision: precision,
            searchDelay: searchDelay,
            clock: clock,
            now: now,
            log: log
        )
    }

    func sharing(
        durations: SharingDurations = .standard,
        recipientPolicy: RecipientPolicy = .standard,
        stopPolicy: SharingStopPolicy = .standard,
        delivery: (any LocationShareDelivery)? = nil
    ) -> LiveLocationModel {
        LiveLocationModel(
            source: source,
            delivery: delivery ?? self.delivery,
            durations: durations,
            recipientPolicy: recipientPolicy,
            stopPolicy: stopPolicy,
            store: store,
            clock: clock,
            now: now,
            log: log
        )
    }

    func channels(
        radius: Distance = .kilometers(1),
        refreshInterval: Duration? = .seconds(300)
    ) -> NearbyChannelsModel {
        NearbyChannelsModel(
            source: source,
            radius: radius,
            refreshInterval: refreshInterval,
            clock: clock,
            now: now,
            log: log
        )
    }

    /// The entries written under `category`.
    func entries(_ category: String) -> [LogEntry] {
        sink.entries.filter { $0.category == category }
    }

    /// Whether an entry under `category` at `level` says `fragment`.
    func logged(_ level: LogLevel, _ category: String, _ fragment: String) -> Bool {
        sink.entries.contains { $0.level == level && $0.category == category && $0.message.contains(fragment) }
    }
}

extension Place {
    static let cafe = Place(id: "place-cafe", name: "Zebra Café", address: "1 Zebra Lane", coordinate: Spot.cafe)
    static let park = Place(id: "place-park", name: "Zebra Park", coordinate: Spot.farAway)
}
