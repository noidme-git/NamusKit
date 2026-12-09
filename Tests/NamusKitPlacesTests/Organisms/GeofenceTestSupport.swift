import Foundation
import NamusKitCore
import NamusKitTesting
import Synchronization
@testable import NamusKitPlaces

// What the geofence tests share to call the monitor while it waits on the system, and to know when a call waits.

/// A source that can hold the monitor's next read of its regions until the test lets it go, so a test can call the
/// monitor while it waits on the system. The read waits on the source's own clock; everything else goes to the scripted
/// source it wraps.
final class HeldRegionsSource: LocationSource {
    /// The scripted source behind it, which the test reports through.
    let base: ScriptedLocationSource
    /// The clock a held read waits on.
    private let clock = ManualClock(startDate: testStartDate)
    private let holdsNextRead = Mutex(false)

    init(_ base: ScriptedLocationSource) {
        self.base = base
    }

    /// Holds the next read of ``monitoredRegions`` until ``release()``.
    func holdNextRead() {
        holdsNextRead.withLock { $0 = true }
    }

    /// Returns once a read is held.
    func waitUntilHeld() async {
        await clock.waitForSleepers(count: 1)
    }

    /// Lets the held read go on.
    func release() {
        clock.advance(by: .seconds(1))
    }

    var authorization: LocationAuthorization {
        get async { await base.authorization }
    }

    func requestAuthorization(_ scope: LocationAuthorization.Scope) async -> LocationAuthorization {
        await base.requestAuthorization(scope)
    }

    func authorizationUpdates() -> AsyncStream<LocationAuthorization> {
        base.authorizationUpdates()
    }

    func locationUpdates() -> AsyncStream<LocationUpdate> {
        base.locationUpdates()
    }

    func startMonitoring(_ region: Region, identifier: String) async {
        await base.startMonitoring(region, identifier: identifier)
    }

    func stopMonitoring(_ identifier: String) async {
        await base.stopMonitoring(identifier)
    }

    var monitoredRegions: [String: MonitoredRegion] {
        get async {
            let isHeld = holdsNextRead.withLock { holds in
                defer { holds = false }
                return holds
            }
            if isHeld {
                try? await clock.sleep(for: .seconds(1))
            }
            return await base.monitoredRegions
        }
    }

    func regionUpdates() -> AsyncStream<RegionUpdate> {
        base.regionUpdates()
    }
}

/// A log sink a test can wait on: it keeps every entry, and ``waitForEntry(containing:)`` returns once one holds a
/// text, such as the line a monitor writes when a call waits for an earlier one.
final class AwaitedLogSink: LogSink {
    private struct Waiter {
        let fragment: String
        let continuation: CheckedContinuation<Void, Never>
    }

    private struct State {
        var entries: [LogEntry] = []
        var waiters: [UInt64: Waiter] = [:]
        var lastID: UInt64 = 0
    }

    private let state = Mutex(State())

    func record(_ entry: LogEntry) {
        let ready = state.withLock { state in
            state.entries.append(entry)
            let ready = state.waiters.filter { entry.message.contains($0.value.fragment) }
            for id in ready.keys {
                state.waiters[id] = nil
            }
            return ready.values.map(\.continuation)
        }
        ready.forEach { $0.resume() }
    }

    /// Returns once an entry holds `fragment`, at once if one does already, or early if the waiting task is
    /// cancelled, so a test with a time limit fails instead of hanging.
    func waitForEntry(containing fragment: String) async {
        let id = state.withLock { state in
            state.lastID += 1
            return state.lastID
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let isWaiting = state.withLock { state in
                    let isLogged = state.entries.contains { $0.message.contains(fragment) }
                    guard !Task.isCancelled, !isLogged else { return false }
                    state.waiters[id] = Waiter(fragment: fragment, continuation: continuation)
                    return true
                }
                if !isWaiting {
                    continuation.resume()
                }
            }
        } onCancel: {
            state.withLock { $0.waiters.removeValue(forKey: id) }?.continuation.resume()
        }
    }
}
