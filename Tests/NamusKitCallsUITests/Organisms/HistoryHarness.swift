import Foundation
import NamusKitCalls
import NamusKitCore
import NamusKitTesting
import NamusKitUI
import Synchronization
import Testing
@testable import NamusKitCallsUI

/// A file store whose next call to one operation waits until the test lets it go on, as a slow disk would: for tests of
/// what happens while the history reads or writes its file. Every other call goes straight to the store underneath.
final class HeldFileStore: FileStore {
    /// The operations a store can hold.
    enum Operation: Sendable, Hashable {
        case load
        case save
    }

    private let base: any FileStore
    private let held = Mutex<Operation?>(nil)
    private let gate = DispatchSemaphore(value: 0)
    private let arrivals: AsyncStream<Void>
    private let arrival: AsyncStream<Void>.Continuation

    init(_ base: any FileStore) {
        self.base = base
        (arrivals, arrival) = AsyncStream.makeStream(of: Void.self)
    }

    /// Makes the next call to `operation` wait until ``release()``.
    func hold(_ operation: Operation) {
        held.withLock { $0 = operation }
    }

    /// Waits until the held call has come in, and waits.
    func waitUntilHeld() async {
        for await _ in arrivals {
            return
        }
    }

    /// Lets the held call go on.
    func release() {
        gate.signal()
    }

    func load(_ path: String) throws -> Data? {
        wait(for: .load)
        return try base.load(path)
    }

    func save(_ data: Data, to path: String) throws {
        wait(for: .save)
        try base.save(data, to: path)
    }

    func remove(_ path: String) throws {
        try base.remove(path)
    }

    func contentsOfDirectory(at path: String) throws -> [String] {
        try base.contentsOfDirectory(at: path)
    }

    func removeAll() throws {
        try base.removeAll()
    }

    /// Waits for ``release()`` if `operation` is the one held, once.
    private func wait(for operation: Operation) {
        let holds = held.withLock { held in
            guard held == operation else { return false }
            held = nil
            return true
        }
        guard holds else { return }
        arrival.yield()
        gate.wait()
    }
}

/// A call center with no system screen and no media, a history over it kept in memory, and the clock both run on.
@MainActor
struct HistoryHarness {
    static let path = "call-history.json"

    let clock: ManualClock
    let center: CallCenter
    /// Where the history's file is kept, read directly by the tests.
    let base: InMemoryFileStore
    /// The store the history uses, which fails as a test says.
    let files: FaultInjectingFileStore
    /// The same store, holding a call to it when a test says.
    let held: HeldFileStore
    let history: CallHistoryModel

    init(limit: Int = 500, log: Log = .disabled) {
        let clock = ManualClock()
        self.clock = clock
        center = CallCenter(system: InAppCallSystem(), media: SilentMediaEngine(), clock: clock, now: { clock.date })
        let base = InMemoryFileStore()
        self.base = base
        files = FaultInjectingFileStore(base)
        held = HeldFileStore(files)
        history = CallHistoryModel(
            center: center,
            directory: TestDirectory(),
            files: held,
            limit: limit,
            calendar: utc,
            now: { clock.date },
            log: log
        )
    }

    /// Writes `records` as the history's file, as an earlier run would have.
    func seed(_ records: [CallRecord]) throws {
        try base.save(CallHistoryArchive.encode(records), to: Self.path)
    }

    /// The records in the history's file; nil when there's no file.
    func saved() throws -> [CallRecord]? {
        try base.load(Self.path).map { try CallHistoryArchive.decode($0).records }
    }

    /// Waits until every write to the file the history began has finished.
    func waitForSaves() async {
        await history.lastWrite?.value
    }

    /// A call from this device that the other side answers, through for `seconds`, then hung up here.
    @discardableResult
    func talk(to handle: CallHandle = sam, for seconds: Int64) async throws -> Call {
        let call = try await center.startCall(to: handle)
        _ = await eventually { history.startDates[call.id] != nil }
        center.reportAnswered(call.id)
        center.reportConnected(call.id)
        clock.advance(by: .seconds(seconds))
        try center.end(call.id)
        return call
    }

    /// A call to this device that nobody answers: the caller gives up.
    @discardableResult
    func miss(from handle: CallHandle = ana) async throws -> Call {
        let call = try await center.reportIncomingCall(IncomingCall(id: UUID(), handle: handle))
        center.reportEnded(call.id, reason: .remoteHungUp)
        return call
    }
}
