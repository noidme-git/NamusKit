import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting
import Observation
import Synchronization
import Testing
@testable import NamusKitPlacesUI

// The places the tests use, and the waits they share. Coordinates are made up for the tests; the log tests check that
// none of their digits, nor any geohash of them, reaches a log.

enum Spot {
    /// A point in a city, away from any pole or the 180th meridian.
    static let home = Coordinate(latitude: 51.507_412, longitude: -0.127_758)!
    /// About 2.3 km north-east of ``home``.
    static let cafe = Coordinate(latitude: 51.523_771, longitude: -0.108_211)!
    /// About 40 km away from ``home``.
    static let farAway = Coordinate(latitude: 51.752_021, longitude: -1.257_726)!
    /// Next to the North Pole, where cells are slivers.
    static let pole = Coordinate(latitude: 89.99, longitude: 10)!

    /// Text that would give a spot away in a log: its coordinates' leading digits, and its geohashes of 4 to 9
    /// characters.
    static func giveaways(_ coordinates: [Coordinate] = [home, cafe, farAway]) -> [String] {
        coordinates.flatMap { coordinate in
            [
                String(format: "%.3f", coordinate.latitude),
                String(format: "%.3f", coordinate.longitude)
            ] + (4...9).map { Geohash(coordinate, length: $0).rawValue }
        }
    }
}

/// A location at `coordinate`, measured to `accuracy`, dated `date`.
func location(_ coordinate: Coordinate, accuracy: Distance = .meters(10), at date: Date) -> Location {
    Location(coordinate: coordinate, accuracy: accuracy, date: date)
}

/// The access a test's person gives: while in use.
let granted = LocationAuthorization(access: .granted(.whileInUse))

/// How many turns other tasks get before a test decides: far beyond what any change here takes.
let settleTurns = 10_000

/// Lets other tasks run until `condition` holds, without sleeping: true once it holds, false if it never does within
/// ``settleTurns`` turns.
@MainActor
func eventually(_ condition: @MainActor () -> Bool) async -> Bool {
    for _ in 0..<settleTurns {
        if condition() { return true }
        await Task.yield()
    }
    return condition()
}

/// Lets other tasks run for a while, for a test that checks something doesn't happen.
@MainActor
func settle() async {
    for _ in 0..<settleTurns {
        await Task.yield()
    }
}

/// Waits until `condition` holds, without sleeping or polling: it reads the condition again each time an observable
/// value it reads changes. A suite's time limit ends a wait that never comes: the wait gives up when its task is
/// cancelled, and the test's expectations after it fail.
@MainActor
func waitUntil(_ condition: @escaping @MainActor () -> Bool) async {
    while !Task.isCancelled {
        let wake = Wake()
        let holds = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                wake.set(continuation)
                let holds = withObservationTracking {
                    condition()
                } onChange: {
                    wake.resume(returning: false)
                }
                if holds {
                    wake.resume(returning: true)
                }
            }
        } onCancel: {
            wake.resume(returning: false)
        }
        if holds {
            return
        }
    }
}

/// Resumes a wait once, whichever of its callers comes first: a change, the condition holding, or cancellation.
private final class Wake: Sendable {
    private struct State {
        var continuation: CheckedContinuation<Bool, Never>?
        var isDone = false
    }

    private let state = Mutex(State())

    func set(_ continuation: CheckedContinuation<Bool, Never>) {
        let isDone = state.withLock { state in
            if !state.isDone {
                state.continuation = continuation
            }
            return state.isDone
        }
        if isDone {
            continuation.resume(returning: false)
        }
    }

    func resume(returning holds: Bool) {
        let continuation = state.withLock { state in
            defer {
                state.continuation = nil
                state.isDone = true
            }
            return state.isDone ? nil : state.continuation
        }
        continuation?.resume(returning: holds)
    }
}
