import Foundation
import NamusKitCore
import NamusKitCoreTesting
@testable import NamusKitModeration
import NamusKitSync
import Testing

/// The tickets live in one versioned file under the desk's directory: restored at a relaunch, left as they are in a
/// newer version, removed when they can't be read, and forgotten 90 days after they end; a store that can't be read
/// now fails the start.
@Suite(.timeLimit(.minutes(1)))
struct ReportDeskStorageTests {
    /// The path of the tickets file under the desk's default directory.
    static let ticketsPath = "reports/tickets"

    @Test("A relaunch restores the tickets, then applies the operator's update to one")
    func relaunchThenUpdate() async throws {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        let report = try DeskSamples.report()
        let sent = try await fixture.fileAndSend(report)

        let relaunched = try fixture.relaunched()
        try await relaunched.desk.start()
        #expect(await relaunched.desk.tickets() == [sent])
        #expect(await relaunched.desk.recordMatches(sent.number) == true)
        await relaunched.desk.receive(ReportDeskTests.update(report, .acknowledged, at: 60, clock: fixture.clock))
        #expect(await relaunched.ticket(report.id)?.state == .acknowledged)

        let again = try relaunched.relaunched()
        try await again.desk.start()
        #expect(await again.ticket(report.id)?.state == .acknowledged)
        #expect(await again.ticket(report.id)?.acknowledgedDate == fixture.clock.startDate.addingTimeInterval(60))
    }

    @Test("An update that comes before the relaunched desk has started is applied once it starts")
    func updateBeforeStart() async throws {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        let report = try DeskSamples.report()
        _ = try await fixture.fileAndSend(report)

        let relaunched = try fixture.relaunched()
        await relaunched.desk.receive(ReportDeskTests.update(report, .acknowledged, at: 60, clock: fixture.clock))
        try await relaunched.desk.start()
        #expect(await relaunched.ticket(report.id)?.state == .acknowledged)
    }

    @Test("A report still waiting at a relaunch is sent after it")
    func waitingAcrossARelaunch() async throws {
        let fixture = try DeskFixture()
        await fixture.service.setError(.unavailable, for: .file)
        try await fixture.desk.start()
        let ticket = try await fixture.desk.file(DeskSamples.report())
        #expect(await eventually { await fixture.service.callCount(of: .file) == 1 })

        await fixture.service.setError(nil, for: .file)
        let relaunched = try fixture.relaunched()
        try await relaunched.desk.start()
        #expect(await relaunched.waitFor(.sent, of: ticket.id))
        #expect(await fixture.service.reports.map(\.id) == [ticket.id])
    }

    @Test("A ticket kept waiting whose report the outbox no longer holds fails at the next start, to file again")
    func waitingWithoutItsReport() async throws {
        let fixture = try DeskFixture()
        await fixture.service.setError(.unavailable, for: .file)
        try await fixture.desk.start()
        let ticket = try await fixture.desk.file(DeskSamples.report())
        #expect(await eventually { await fixture.service.callCount(of: .file) == 1 })
        // As when the app ends after keeping the ticket and before its report is queued.
        try fixture.files.remove(Self.outboxPath)

        let relaunched = try fixture.relaunched()
        try await relaunched.desk.start()
        #expect(await relaunched.ticket(ticket.id)?.state == .failed)
    }

    @Test("A report the operator took is never failed by the outbox, even when the outbox kept a copy at a relaunch")
    func takenReportLeftInTheOutbox() async throws {
        let fixture = try DeskFixture()
        await fixture.service.setError(.unavailable, for: .file)
        try await fixture.desk.start()
        let ticket = try await fixture.desk.file(DeskSamples.report())
        #expect(await eventually { fixture.clock.pendingWaits.contains { $0 <= .seconds(1) } })
        let queued = try Self.outboxFiles(in: fixture.files)
        #expect(queued.isEmpty == false)
        await fixture.service.setError(nil, for: .file)
        fixture.clock.advance(by: .seconds(1))
        #expect(await fixture.waitFor(.sent, of: ticket.id))
        // The ticket is sent before the outbox lets the report go: restored sooner, its files would go with it.
        #expect(await eventually { (try? Self.outboxFiles(in: fixture.files).isEmpty) == true })
        // As when the app ends after the operator took the report and before it left the outbox.
        for (path, data) in queued {
            try fixture.files.save(data, to: path)
        }

        let relaunched = try fixture.relaunched()
        try await relaunched.desk.start()
        fixture.clock.advance(by: .seconds(8 * 86_400))
        #expect(await eventually { fixture.clock.pendingWaits.isEmpty })
        #expect(await relaunched.ticket(ticket.id)?.state == .sent)
        #expect(try Self.outboxFiles(in: fixture.files).isEmpty)
    }

    @Test("A ticket kept waiting whose report the operator took unheard is sent at the relaunch, and the report leaves")
    func takenBeforeTheDeskHeard() async throws {
        let fixture = try DeskFixture()
        await fixture.service.setError(.unavailable, for: .file)
        try await fixture.desk.start()
        let ticket = try await fixture.desk.file(DeskSamples.report())
        #expect(await eventually { fixture.clock.pendingWaits.contains { $0 <= .seconds(1) } })
        try await Self.operatorTakesUnheard(ticket.id, in: fixture.files, now: { fixture.clock.date })

        let relaunched = try fixture.relaunched()
        try await relaunched.desk.start()
        #expect(await relaunched.ticket(ticket.id)?.state == .sent)
        #expect(try Self.outboxFiles(in: fixture.files).isEmpty)
        #expect(await fixture.service.callCount(of: .file) == 1)
    }

    /// The path of the desk's outbox under its default directory.
    static let outboxPath = "reports/outbox"

    /// Has an outbox of its own, over the desk's files in `store`, hand the waiting report `id` to an operator that
    /// takes it without the desk hearing, as when the app ends after the operator took a report and before the desk was
    /// told: the outbox's files then hold the report taken, and the tickets file its ticket waiting.
    static func operatorTakesUnheard(
        _ id: Report.ID,
        in store: some FileStore,
        now: @escaping @Sendable () -> Date
    ) async throws {
        let outbox = Outbox(
            transports: [TakingTransport()],
            store: store,
            directory: outboxPath,
            clock: ManualClock(),
            now: now
        )
        try await outbox.start()
        let destination = ReportTransport.destination(for: id)
        #expect(await eventually { await outbox.state(of: id.rawValue, to: destination) == .accepted })
        await outbox.stop()
    }

    /// The outbox's files, by their paths.
    static func outboxFiles(in store: some FileStore) throws -> [String: Data] {
        var files: [String: Data] = [:]
        for name in try store.contentsOfDirectory(at: outboxPath) {
            files["\(outboxPath)/\(name)"] = try store.load("\(outboxPath)/\(name)")
        }
        return files
    }

    @Test("A tickets file in a newer version is left as it is, and the desk starts empty without writing it")
    func newerFile() async throws {
        let fixture = try DeskFixture()
        // Version 2, in the envelope's one byte of LEB128, then whatever that version holds.
        let newer = Data([0x02]) + Data(#"{"tickets":[],"more":true}"#.utf8)
        try fixture.files.save(newer, to: Self.ticketsPath)
        try await fixture.desk.start()
        #expect(await fixture.desk.tickets().isEmpty)

        let ticket = try await fixture.desk.file(DeskSamples.report())
        #expect(await fixture.waitFor(.sent, of: ticket.id))
        #expect(try fixture.files.load(Self.ticketsPath) == newer)
    }

    @Test("A tickets file that can't be read is removed, and the desk starts empty")
    func malformedFile() async throws {
        let fixture = try DeskFixture()
        try fixture.files.save(Data([0x01, 0x7B]), to: Self.ticketsPath)
        try await fixture.desk.start()
        #expect(await fixture.desk.tickets().isEmpty)
        #expect(try fixture.files.load(Self.ticketsPath) == nil)
    }

    @Test("A store that can't be read now fails the start, and filing; the start works once it can")
    func lockedStore() async throws {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        let sent = try await fixture.fileAndSend(DeskSamples.report())

        let relaunched = try fixture.relaunched()
        fixture.files.fail([.load, .contentsOfDirectory], with: CoreError.deviceLocked)
        await #expect(throws: ModerationError.storeFailed) { try await relaunched.desk.start() }
        #expect(await relaunched.desk.tickets().isEmpty)
        await #expect(throws: ModerationError.storeFailed) {
            try await relaunched.desk.file(DeskSamples.report(id: "report-2", on: DeskSamples.item("item-2")))
        }

        fixture.files.stopFailing()
        try await relaunched.desk.start()
        #expect(await relaunched.desk.tickets() == [sent])
    }

    @Test("A ticket closed or failed is kept 90 days after it ended, then goes; an open one stays")
    func pruning() async throws {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        let clock = fixture.clock
        let closed = try DeskSamples.report(id: "report-1")
        _ = try await fixture.fileAndSend(closed)
        let decision = ReportDeskTests.removal(at: clock.startDate.addingTimeInterval(120), appealUntil: nil)
        await fixture.desk.receive(ReportDeskTests.update(closed, .acknowledged, at: 60, clock: clock))
        await fixture.desk.receive(ReportDeskTests.update(closed, .decided, at: 120, clock: clock, decision: decision))
        await fixture.desk.receive(ReportDeskTests.update(closed, .closed, at: 180, clock: clock))
        #expect(await fixture.ticket(closed.id)?.state == .closed)

        await fixture.service.setError(.refused, for: .file)
        let failed = try await fixture.desk.file(DeskSamples.report(id: "report-2", for: "urgent"))
        #expect(await fixture.waitFor(.failed, of: failed.id))
        await fixture.service.setError(.unavailable, for: .file)
        let open = try await fixture.desk.file(DeskSamples.report(id: "report-3", on: DeskSamples.item("item-3")))

        clock.advance(by: .seconds(90 * 86_400 - 1))
        #expect(Set(await fixture.desk.tickets().map(\.id)) == [closed.id, failed.id, open.id])
        clock.advance(by: .seconds(1))
        #expect(await fixture.desk.tickets().map(\.id) == [open.id])

        let relaunched = try fixture.relaunched()
        try await relaunched.desk.start()
        #expect(await relaunched.desk.tickets().map(\.id) == [open.id])
    }
}

/// A way to the operator that takes every report it's handed, and tells no desk.
private struct TakingTransport: Outbox.Transport {
    func canCarry(_ item: Outbox.Item) async -> Bool {
        true
    }

    func send(_ item: Outbox.Item) async -> Outbox.SendOutcome {
        .accepted
    }
}
