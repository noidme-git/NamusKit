import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import Testing

/// A data wipe: the desk adds one step that takes every report on its way out of its outbox and deletes its tickets,
/// so no ticket and no queued report remain, in memory or in its files, and nothing comes back at a relaunch.
@Suite(.timeLimit(.minutes(1)))
struct ReportDeskWipeTests {
    /// Runs a data wipe of the steps `desk` adds, as an app's wipe would.
    func wipe(_ desk: ReportDesk) async -> (steps: [DataWipe.Step], report: DataWipe.Report) {
        var registry = Registry()
        desk.register(into: &registry)
        let steps = registry.entries(of: DataWipe.Step.self)
        return (steps, await DataWipe(steps: steps, journal: InMemoryKeyValueStore()).run())
    }

    @Test("The desk adds one step, in the stop phase, after which no ticket and no queued report remain")
    func wipeLeavesNothing() async throws {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        let sent = try await fixture.fileAndSend(DeskSamples.report(id: "report-1"))
        await fixture.service.setError(.unavailable, for: .file)
        _ = try await fixture.desk.file(DeskSamples.report(id: "report-2", on: DeskSamples.item("item-2")))
        #expect(await eventually { fixture.clock.pendingWaits.contains { $0 <= .seconds(1) } })

        let (steps, report) = await wipe(fixture.desk)
        #expect(steps.map(\.id) == ["report-desk:reports"])
        #expect(steps.map(\.phase) == [.stop])
        #expect(report.isComplete)
        #expect(await fixture.desk.tickets().isEmpty)
        #expect(try fixture.files.contentsOfDirectory(at: "reports").isEmpty)

        // Nothing waits to go any more, so the queued report never reaches the operator, even once it's back.
        #expect(await eventually { fixture.clock.pendingWaits.isEmpty })
        await fixture.service.setError(nil, for: .file)
        fixture.clock.advance(by: .seconds(300))
        #expect(await fixture.service.reports.map(\.id) == [sent.id])

        let relaunched = try fixture.relaunched()
        try await relaunched.desk.start()
        #expect(await relaunched.desk.tickets().isEmpty)
    }

    @Test("A desk wiped before it starts reads nothing kept, and files and sends as usual after it")
    func wipeBeforeStart() async throws {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        _ = try await fixture.fileAndSend(DeskSamples.report(id: "report-1"))

        let relaunched = try fixture.relaunched()
        #expect(await wipe(relaunched.desk).report.isComplete)
        try await relaunched.desk.start()
        #expect(await relaunched.desk.tickets().isEmpty)
        let ticket = try await relaunched.fileAndSend(DeskSamples.report(id: "report-2"))
        #expect(await relaunched.desk.tickets() == [ticket])
    }

    @Test("A wipe removes a tickets file in a newer version too, and the tickets filed after it are kept")
    func wipeOfANewerFile() async throws {
        let fixture = try DeskFixture()
        let newer = Data([0x02]) + Data(#"{"tickets":[],"more":true}"#.utf8)
        try fixture.files.save(newer, to: ReportDeskStorageTests.ticketsPath)
        try await fixture.desk.start()

        #expect(await wipe(fixture.desk).report.isComplete)
        #expect(try fixture.files.load(ReportDeskStorageTests.ticketsPath) == nil)
        let ticket = try await fixture.fileAndSend(DeskSamples.report())

        let relaunched = try fixture.relaunched()
        try await relaunched.desk.start()
        #expect(await relaunched.desk.tickets() == [ticket])
    }

    @Test("A wipe the store refuses fails its step with no ticket left in memory, and erases the files when resumed")
    func lockedStoreWipedLater() async throws {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        _ = try await fixture.fileAndSend(DeskSamples.report(id: "report-1"))
        await fixture.service.setError(.unavailable, for: .file)
        _ = try await fixture.desk.file(DeskSamples.report(id: "report-2", on: DeskSamples.item("item-2")))
        var registry = Registry()
        fixture.desk.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())

        fixture.files.fail([.remove], with: CoreError.deviceLocked)
        #expect(await wipe.run().isComplete == false)
        #expect(await fixture.desk.tickets().isEmpty)
        #expect(try fixture.files.contentsOfDirectory(at: "reports").isEmpty == false)

        fixture.files.stopFailing()
        #expect(await wipe.resume().isComplete)
        #expect(try fixture.files.contentsOfDirectory(at: "reports").isEmpty)
    }

    @Test("An update for a ticket the wipe erased changes nothing, and keeps nothing")
    func updateAfterTheWipe() async throws {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        let report = try DeskSamples.report()
        let number = try await fixture.fileAndSend(report).number

        #expect(await wipe(fixture.desk).report.isComplete)
        try await fixture.operatorMoves(number, to: .acknowledged)
        #expect(await fixture.desk.tickets().isEmpty)
        #expect(try fixture.files.contentsOfDirectory(at: "reports").isEmpty)
    }
}
