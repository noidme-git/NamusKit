import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitCalls
@testable import NamusKitCallsUI

/// A call center with no system screen and no media, the history it keeps in memory, a calls list over it, and the
/// clock they run on.
@MainActor
struct HistoryHarness {
    let clock: ManualClock
    let center: CallCenter
    /// The app's call history.
    let store: CallHistoryStore
    /// Where the history's file is kept, which fails as a test says.
    let files: FaultInjectingFileStore
    /// The calls list.
    let history: CallHistoryModel

    init(log: Log = .disabled) {
        let clock = ManualClock()
        self.clock = clock
        center = CallCenter(system: InAppCallSystem(), media: SilentMediaEngine(), clock: clock, now: { clock.date })
        files = FaultInjectingFileStore(InMemoryFileStore())
        store = CallHistoryStore(center: center, files: files, now: { clock.date })
        history = CallHistoryModel(history: store, directory: TestDirectory(), calendar: utc, log: log)
    }

    /// A call from this device that the other side answers, through for `seconds`, then hung up here.
    @discardableResult
    func talk(to handle: CallHandle = sam, for seconds: Int64) async throws -> Call {
        let call = try await center.startCall(to: handle)
        _ = await eventually { store.startDates[call.id] != nil }
        center.reportAnswered(call.id)
        center.reportConnected(call.id)
        clock.advance(by: .seconds(seconds))
        try center.end(call.id)
        return call
    }

    /// A call to this device that nobody answers: the caller gives up. The history has recorded it on return.
    @discardableResult
    func miss(from handle: CallHandle = ana, displayName: String? = nil) async throws -> Call {
        let incoming = IncomingCall(id: UUID(), handle: handle, displayName: displayName)
        let call = try await center.reportIncomingCall(incoming)
        center.reportEnded(call.id, reason: .remoteHungUp)
        _ = await eventually { store.records.contains { $0.id == call.id } }
        return call
    }
}
