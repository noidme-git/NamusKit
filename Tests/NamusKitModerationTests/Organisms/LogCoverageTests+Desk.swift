import Foundation
import NamusKitCore
import NamusKitCoreTesting
@testable import NamusKitModeration
import NamusKitSync
import Testing

/// What the report desk writes: under "moderation.desk", each send under "moderation.transport", and its outbox under
/// "sync"; states, counts, kinds of subject and error cases, never a report's words, its answers or evidence, an
/// appeal's statement, a subject's identifiers, a report's identifier, its ticket's number or its record digest.
///
/// The tests file, send, answer, appeal, keep, relaunch and wipe reports whose every piece of personal data names
/// "zebra", check the entries each step writes, and check that no entry shows any of it. ``DeskLogCheck`` holds what
/// they share.
extension LogCoverageTests {
    @Test("Filing, its checks and its limits log kinds, states and counts, never the report")
    func deskFilingEntries() async throws {
        let check = DeskLogCheck()
        let fixture = try check.fixture(limits: ReportDesk.Limits(report: Report.Limits(maximumDetailsLength: 40)))
        await #expect(throws: ModerationError.storeFailed) { try await fixture.desk.file(DeskPersonal.report()) }
        try await fixture.desk.start()
        try await fixture.desk.start()
        await fixture.desk.retry()
        let reader = Task { [desk = fixture.desk] in
            for await _ in await desk.updates() {}
        }
        #expect(await eventually { check.sink.entries.contains { $0.message.hasPrefix("A reader follows") } })
        let report = try DeskPersonal.report()
        _ = try await fixture.fileAndSend(report)
        _ = try await fixture.desk.file(report)
        let message = try DeskPersonal.message()
        await #expect(throws: ModerationError.unknownReason) {
            try await fixture.desk.file(DeskPersonal.report(id: "zebra-report-2", on: message, for: "fake"))
        }
        await #expect(throws: ModerationError.invalidReport) {
            try await fixture.desk.file(DeskPersonal.report(id: "zebra-report-3", details: DeskPersonal.longDetails))
        }
        let asking = try check.fixture(catalogue: DeskSamples.catalogueAskingForDetails())
        try await asking.desk.start()
        await #expect(throws: ModerationError.invalidReport) {
            try await asking.desk.file(DeskPersonal.report(id: "zebra-report-3", for: "other", details: " "))
        }
        reader.cancel()
        _ = await check.sink.waitForEntry { $0.message.hasPrefix("A reader stopped") }
        let full = try check.fixture(limits: ReportDesk.Limits(maximumOpenTickets: 1))
        try await full.desk.start()
        _ = try await full.desk.file(DeskPersonal.report())
        await #expect(throws: ModerationError.listFull) {
            try await full.desk.file(DeskPersonal.report(id: "zebra-report-4", on: message))
        }

        check.expect([
            (.warning, "Asked to file a report before the tickets were read: refused"),
            (.info, "Started with 0 tickets, 0 open"),
            (.debug, "Asked to start while started: nothing to do"),
            (.info, "Trying the reports on their way at once"),
            (.debug, "A reader follows the tickets: 1 in all"),
            (.debug, "Read the catalogue: 3 reasons"),
            (.info, "Filed a report on an item: 1 open"),
            (.info, "A report on an item repeats one filed before: its ticket stands"),
            (.warning, "A report on a message named a reason the catalogue doesn't list for it: refused"),
            (.warning, "A report on an item is past the limits of a report: refused"),
            (.warning, "A report on an item has no details for a reason that requires them: refused"),
            (.debug, "A reader stopped following the tickets: 0 left"),
            (.warning, "A report would pass the most open tickets, 1: refused")
        ], under: "moderation.desk")
        try check.expectNothingPersonal()
    }

    @Test("The operator's answers and the hourly limit log states, error cases and counts, never the report")
    func deskAnswerEntries() async throws {
        let check = DeskLogCheck()
        let fixture = try check.fixture(limits: ReportDesk.Limits(maximumReportsPerHour: 3))
        try await fixture.desk.start()
        _ = try await fixture.fileAndSend(DeskPersonal.report())
        await fixture.service.setError(.refused, for: .file)
        let refused = try await fixture.desk.file(DeskPersonal.report(id: "zebra-report-2", for: "urgent"))
        #expect(await fixture.waitFor(.failed, of: refused.id))
        await fixture.service.setError(.rateLimited(retryAfter: .seconds(30)), for: .file)
        _ = try await fixture.desk.file(DeskPersonal.report(id: "zebra-report-3", on: DeskPersonal.message()))
        #expect(await eventually { fixture.clock.pendingWaits.contains(.seconds(30)) })
        await fixture.service.setError(.unavailable, for: .file)
        fixture.clock.advance(by: .seconds(30))
        // The operator counts the 4th send as it arrives; the transport logs the answer only once it's back.
        #expect(await eventually {
            check.sink.entries.contains { entry in
                entry.category == "moderation.transport"
                    && entry.message.contains("ModerationError.unavailable, so it's tried again")
            }
        })
        let person = try DeskPersonal.person()
        await #expect(throws: ModerationError.rateLimited(retryAfter: .seconds(3_570))) {
            try await fixture.desk.file(DeskPersonal.report(id: "zebra-report-4", on: person))
        }

        check.expect([
            (.info, "The operator took a report: sent, 1 open"),
            (.warning, "The operator refused a report, ModerationError.refused: it failed"),
            (.info, "Filed a report on a message: 2 open"),
            (.warning, "A report would pass the most reports an hour, 3: it waits")
        ], under: "moderation.desk")
        check.expect([
            (.info, "Sent a report: accepted, sent"),
            (.warning, "Sent a report: refused, ModerationError.refused"),
            (.warning, "Sent a report: rate limited, so it waits"),
            (.warning, "Sent a report: ModerationError.unavailable, so it's tried again")
        ], under: "moderation.transport")
        try check.expectNothingPersonal()
    }

    @Test("The operator's updates log moves and counts, never a number")
    func deskUpdateEntries() async throws {
        let check = DeskLogCheck()
        let fixture = try check.fixture()
        let report = try DeskPersonal.report()
        let number = ReportTicket.Number(report.id)
        for second in 0...ReportDesk.earlyUpdateLimit {
            await fixture.desk.receive(ReportTicket.Update(
                number: try DeskPersonal.stranger, state: .acknowledged, date: fixture.clock.date + TimeInterval(second)
            ))
        }
        try await fixture.desk.start()
        _ = try await fixture.fileAndSend(report)
        let acknowledged = try await fixture.service.move(number, to: .acknowledged, dueDate: fixture.clock.date)
        let decided = try await fixture.service.move(number, to: .decided, decision: DeskPersonal.decision(fixture))
        await fixture.desk.receive(decided)
        await fixture.desk.receive(acknowledged)
        await fixture.desk.receive(acknowledged)

        check.expect([
            (.debug, "An update came before the tickets were read: it waits for them"),
            (.warning, "An update came before the tickets were read, past the most kept: ignored"),
            (.notice, "Ignored an update for a ticket the desk doesn't hold: "),
            (.debug, "An update waits for the ones before it: 1 waiting"),
            (.info, "A ticket moved from sent to decided"),
            (.notice, "Ignored 1 updates that came again or that the states refuse: ")
        ], under: "moderation.desk")
        try check.expectNothingPersonal()
    }

    @Test("Appeals log refusals, error cases and moves, never a number or a statement")
    func deskAppealEntries() async throws {
        let check = DeskLogCheck()
        let fixture = try check.fixture()
        let report = try DeskPersonal.report()
        let number = ReportTicket.Number(report.id)
        let statement = DeskPersonal.statement
        await #expect(throws: ModerationError.storeFailed) {
            try await fixture.desk.appeal(number, statement: statement)
        }
        try await fixture.desk.start()
        _ = try await fixture.fileAndSend(report)
        await #expect(throws: ModerationError.refused) { try await fixture.desk.appeal(number, statement: statement) }
        await #expect(throws: ModerationError.refused) {
            try await fixture.desk.appeal(try DeskPersonal.stranger, statement: statement)
        }
        try await fixture.operatorMoves(number, to: .acknowledged)
        try await fixture.operatorMoves(number, to: .decided, decision: DeskPersonal.decision(fixture))
        await #expect(throws: ModerationError.invalidReport) {
            try await fixture.desk.appeal(number, statement: DeskPersonal.longDetails)
        }
        await fixture.service.setError(.unavailable, for: .appeal)
        await #expect(throws: ModerationError.unavailable) {
            try await fixture.desk.appeal(number, statement: statement)
        }
        await fixture.service.setError(nil, for: .appeal)
        await fixture.service.hold(.appeal)
        let appeal = Task { try await fixture.desk.appeal(number, statement: statement) }
        #expect(await eventually { await fixture.service.callCount(of: .appeal) == 2 })
        await #expect(throws: ModerationError.duplicate) { try await fixture.desk.appeal(number, statement: statement) }
        // The operator's word closes the ticket as it reaches the desk, while its own copy still takes the appeal.
        await fixture.desk.receive(ReportTicket.Update(number: number, state: .closed, date: fixture.clock.date))
        await fixture.service.release(.appeal)
        try await appeal.value

        let appealed = try check.fixture()
        try await appealed.desk.start()
        _ = try await appealed.fileAndSend(report)
        try await appealed.operatorMoves(number, to: .acknowledged)
        try await appealed.operatorMoves(number, to: .decided, decision: DeskPersonal.decision(appealed))
        try await appealed.desk.appeal(number, statement: statement)

        check.expect([
            (.warning, "Asked to appeal before the tickets were read: refused"),
            (.warning, "Asked to appeal a sent ticket whose decision takes no appeal now: refused"),
            (.warning, "Asked to appeal a ticket the desk doesn't hold: refused"),
            (.warning, "An appeal's statement is past the limits of a report: refused"),
            (.warning, "Couldn't appeal a decision: ModerationError.unavailable"),
            (.warning, "Asked to appeal a ticket whose appeal is on its way: refused"),
            (.info, "A ticket moved from decided to closed"),
            (.notice, "A ticket moved while its appeal was sent: it stays as it is"),
            (.info, "Appealed a decision: the ticket is appealed")
        ], under: "moderation.desk")
        try check.expectNothingPersonal()
    }

    @Test("Reading the tickets and bringing them in line with the outbox at a relaunch log versions and states")
    func deskRelaunchEntries() async throws {
        let check = DeskLogCheck()
        let newer = try check.fixture()
        try newer.files.save(Data([0x02]) + Data(#"{"zebra":true}"#.utf8), to: ReportDeskStorageTests.ticketsPath)
        try await newer.desk.start()
        _ = try await newer.desk.file(DeskPersonal.report())
        let malformed = try check.fixture()
        try malformed.files.save(Data([0x01, 0x7B]), to: ReportDeskStorageTests.ticketsPath)
        try await malformed.desk.start()

        let report = try DeskPersonal.report()

        // The report was sent, but the app ended before it left the outbox.
        let movedOn = try check.fixture()
        let (_, queued) = try await queueUnsent(report, on: movedOn)
        await movedOn.service.setError(nil, for: .file)
        movedOn.clock.advance(by: .seconds(1))
        #expect(await movedOn.waitFor(.sent, of: report.id))
        // The ticket is sent before the outbox lets the report go: restored sooner, its files would go with it.
        #expect(await eventually { (try? ReportDeskStorageTests.outboxFiles(in: movedOn.files).isEmpty) == true })
        for (path, data) in queued {
            try movedOn.files.save(data, to: path)
        }
        await movedOn.service.hold(.file)
        try await movedOn.relaunched().desk.start()
        await movedOn.service.release(.file)

        // The ticket was kept, but the app ended before its report reached the outbox.
        let lost = try check.fixture()
        _ = try await queueUnsent(report, on: lost)
        try lost.files.remove(ReportDeskStorageTests.outboxPath)
        let lostAgain = try lost.relaunched()
        try await lostAgain.desk.start()
        #expect(await lostAgain.ticket(report.id)?.state == .failed)

        // The operator took the report, but the app ended before the desk heard.
        let taken = try check.fixture()
        _ = try await queueUnsent(report, on: taken)
        try await ReportDeskStorageTests.operatorTakesUnheard(report.id, in: taken.files, now: { taken.clock.date })
        let takenAgain = try taken.relaunched()
        try await takenAgain.desk.start()
        #expect(await takenAgain.ticket(report.id)?.state == .sent)

        check.expect([
            (.notice, "The tickets are in version 2, newer than the kit reads: they're left as they are"),
            (.debug, "Left the tickets file in its newer version as it is"),
            (.warning, "Couldn't read the tickets: removed"),
            (.notice, "A report whose ticket moved on left the outbox"),
            (.warning, "A report the outbox no longer holds failed"),
            (.notice, "A report the operator took before the relaunch is sent")
        ], under: "moderation.desk")
        try check.expectNothingPersonal()
    }

    /// Starts `fixture`'s desk and files `report` while the operator can't be reached, and gives back the tickets file
    /// and the outbox's files once the report waits to be tried again.
    private func queueUnsent(
        _ report: Report,
        on fixture: DeskFixture
    ) async throws -> (tickets: Data, outbox: [String: Data]) {
        try await fixture.desk.start()
        await fixture.service.setError(.unavailable, for: .file)
        _ = try await fixture.desk.file(report)
        #expect(await eventually { fixture.clock.pendingWaits.contains { $0 <= .seconds(1) } })
        let tickets = try #require(try fixture.files.load(ReportDeskStorageTests.ticketsPath))
        return (tickets, try ReportDeskStorageTests.outboxFiles(in: fixture.files))
    }

    @Test("Keeping, forgetting and wiping the tickets log counts and errors, never a ticket")
    func deskKeepingEntries() async throws {
        let check = DeskLogCheck()
        let fixture = try check.fixture()
        try await fixture.desk.start()
        await fixture.service.setError(.refused, for: .file)
        let refused = try await fixture.desk.file(DeskPersonal.report())
        #expect(await fixture.waitFor(.failed, of: refused.id))
        await fixture.service.setError(.unavailable, for: .file)
        fixture.files.fail([.save], with: CoreError.outOfSpace)
        let kept = try await fixture.desk.file(DeskPersonal.report(id: "zebra-report-2", on: DeskPersonal.message()))
        fixture.files.stopFailing()
        fixture.clock.advance(by: .seconds(90 * 86_400))
        #expect(await fixture.desk.tickets().map(\.id) == [kept.id])

        var registry = Registry()
        fixture.desk.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())
        fixture.files.fail([.remove], with: CoreError.deviceLocked)
        #expect(await wipe.run().isComplete == false)
        fixture.files.stopFailing()
        #expect(await wipe.resume().isComplete)

        check.expect([
            (.error, "Couldn't keep the tickets for the next launch: CoreError.outOfSpace"),
            (.info, "Forgot 1 tickets that ended long enough ago: 1 kept"),
            (.debug, "Added the step that removes every ticket and report on its way to the registry"),
            (.error, "Couldn't remove the tickets: CoreError.deviceLocked"),
            (.notice, "Removed 0 tickets and the reports on their way")
        ], under: "moderation.desk")
        try check.expectNothingPersonal()
    }

    @Test("A store that can't be read fails the start in the log, and the outbox's giving up fails a ticket")
    func deskFailureEntries() async throws {
        let check = DeskLogCheck()
        let fixture = try check.fixture()
        fixture.files.fail([.load, .contentsOfDirectory], with: CoreError.deviceLocked)
        await #expect(throws: ModerationError.storeFailed) { try await fixture.desk.start() }
        fixture.files.stopFailing()
        try await fixture.desk.start()
        await fixture.service.setError(.unavailable, for: .file)
        let ticket = try await fixture.desk.file(DeskPersonal.report())
        #expect(await eventually { fixture.clock.pendingWaits.contains { $0 <= .seconds(1) } })
        fixture.clock.advance(by: .seconds(8 * 86_400))
        #expect(await fixture.waitFor(.failed, of: ticket.id))

        check.expect([
            (.error, "Couldn't start: the files can't be read now: CoreError.deviceLocked"),
            (.warning, "The outbox gave up on a report, as it expired: it failed")
        ], under: "moderation.desk")
        try check.expectNothingPersonal()
    }

    @Test("An answer the operator gives late, or for another ticket, logs what it means, never the ticket")
    func deskLateAnswerEntries() async throws {
        let check = DeskLogCheck()
        let catalogue = try DeskSamples.catalogue()
        let late = LateOperator(catalogue: catalogue)
        let clock = ManualClock()
        let desk = ReportDesk(
            service: late,
            catalogueSource: { catalogue },
            store: InMemoryFileStore(),
            clock: clock,
            now: { clock.date },
            log: check.log
        )
        try await desk.start()
        let wiped = try await desk.file(DeskPersonal.report())
        #expect(await eventually { await late.waitingCount == 1 })
        var registry = Registry()
        desk.register(into: &registry)
        #expect(await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())
            .run().isComplete)
        await late.answer()
        _ = await check.sink.waitForEntry { $0.message.hasPrefix("The operator took a report the desk no longer") }

        let other = try await desk.file(DeskPersonal.report(id: "zebra-report-2"))
        #expect(await eventually { await late.waitingCount == 1 })
        await late.answer(numbered: wiped.number)
        #expect(await eventually { await desk.tickets().first?.state == .sent })
        #expect(await desk.tickets().map(\.id) == [other.id])

        check.expect([
            (.notice, "The operator took a report the desk no longer holds"),
            (.warning, "The operator took a report and answered for another ticket: only the taking counts")
        ], under: "moderation.desk")
        try check.expectNothingPersonal()
    }

    @Test("The transport refuses an item it can't read, by its error alone")
    func transportEntries() async throws {
        let check = DeskLogCheck()
        let (transport, _) = ReportTransport.make(
            service: InMemoryReportService(catalogue: try DeskSamples.catalogue()),
            log: check.log
        )
        let report = try DeskPersonal.report()
        #expect(await transport.send(Outbox.Item(id: "", destination: "report:", payload: Data())) == .refused)
        #expect(await transport.send(Outbox.Item(
            id: report.id.rawValue,
            destination: ReportTransport.destination(for: report.id),
            payload: Data(DeskPersonal.details.utf8)
        )) == .refused)

        check.expect([
            (.error, "Couldn't read a report's identifier: refused"),
            (.error, "Couldn't read a report to send: refused")
        ], under: "moderation.transport")
        try check.expectNothingPersonal()
    }
}
