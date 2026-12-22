import Foundation
import NamusKitCalls
import NamusKitCore
import NamusKitRTC
import NamusKitTesting
import Testing
@testable import NamusKitCallsRTC

/// Every operation in this kit that changes state, decides or fails writes to the log it's given: at the level
/// docs/KITS.md sets, under its type's category, and never with an address, a candidate line, a description's text, a
/// handle or name the app passed in, or a call's identifier in the clear.
///
/// The tests drive the call media and the reporter, so they sit with the templates.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    /// Each logging type's source, relative to the kit's sources, and the category it writes under.
    static let categories: [String: String] = [
        "Organisms/PeerCallMedia.swift": "calls-rtc.media",
        "Templates/CallConnectionReporter.swift": "calls-rtc.reporter"
    ]

    /// The kit's sources.
    static let sources = URL(filePath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "Sources/NamusKitCallsRTC")

    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let engine = InMemoryPeerConnectionEngine()

    /// The log every part is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    @Test("Call media logs each call's steps under calls-rtc.media, and its sessions under rtc.session")
    func callMediaLogs() async throws {
        let audioSession = InMemoryCallAudioSession()
        let media = PeerCallMedia(
            engine: engine,
            audio: CallAudio(session: audioSession, activation: .byApp, log: log),
            trust: { _ in .contact },
            clock: ImmediateClock(),
            log: log
        )
        let ringing = UUID()
        let ringingCall = Call(id: ringing, direction: .incoming, handle: CallHandle("zebra-handle"))
        await media.prepare(ringingCall)
        await media.prepare(ringingCall)
        let unrung = Call(id: UUID(), direction: .incoming, handle: CallHandle("zebra-handle"), displayName: "Zebra")
        try await media.start(unrung)
        let outgoing = Call(id: UUID(), direction: .outgoing, handle: CallHandle("zebra-handle"))
        try await media.start(outgoing)
        _ = await media.nextDescription()
        try await media.setVideo(true, for: outgoing.id)
        try await media.setVideo(true, for: outgoing.id)
        await media.setHeld(true, for: outgoing)
        await media.startAudio()
        await media.stopAudio()
        await media.stop(outgoing)
        await media.stop(outgoing)
        await #expect(throws: RTCError.sessionNotFound) { try await media.recover(UUID()) }
        await #expect(throws: RTCError.invalidDescription) {
            try await media.receive(SessionDescription(kind: .answer, sdp: "zebra"), for: ringing)
        }
        engine.failNext(.makeOffer, with: .engineFailed(code: 2))
        await #expect(throws: RTCError.engineFailed(code: 2)) {
            try await media.start(Call(id: UUID(), direction: .outgoing, handle: CallHandle("zebra-handle")))
        }

        let category = "calls-rtc.media"
        let call = redactor.redact(ringing)
        expectEntry(.info, category, "Call \(call) rings from a contact")
        expectEntry(.debug, category, "Call \(call) rings already")
        expectEntry(.notice, category, "wasn't prepared as it rang: it's taken as a stranger's")
        expectEntry(.info, category, "Starting the media of outgoing call \(redactor.redact(outgoing.id))")
        expectEntry(.debug, category, "sends its offer")
        expectEntry(.info, category, "turns its video on")
        expectEntry(.debug, category, "has its video on already")
        expectEntry(.info, category, "Holding the media of call")
        expectEntry(.info, category, "Call audio starts")
        expectEntry(.info, category, "Stopping the media of call")
        expectEntry(.debug, category, "has no media to stop")
        expectEntry(.warning, category, "has no session")
        expectEntry(.warning, category, "couldn't take the other side's description: RTCError.invalidDescription")
        expectEntry(.info, category, "media didn't start: RTCError.engineFailed 2")
        expectEntry(.error, "rtc.session", "couldn't make an offer: RTCError.engineFailed 2")
        expectNothingPersonal()
    }

    @Test("The reporter logs each report under calls-rtc.reporter")
    @MainActor
    func reporterLogs() async throws {
        let media = PeerCallMedia(engine: engine, clock: ImmediateClock())
        let center = CallCenter(system: InAppCallSystem(), media: media, clock: ManualClock())
        let call = try await center.startCall(to: CallHandle("zebra-handle"))
        let reporter = CallConnectionReporter(media: media, center: center, log: log)
        reporter.report(.connectionStateChanged(.connected, callID: call.id))
        reporter.report(.connectionStateChanged(.failed, callID: call.id))

        let token = redactor.redact(call.id)
        expectEntry(.debug, "calls-rtc.reporter", "Reporting call \(token) connected")
        expectEntry(.debug, "calls-rtc.reporter", "Reporting call \(token) lost its connection")
        expectNothingPersonal()
    }

    @Test("The media's streams, and a call that doesn't ring here, log under calls-rtc.media")
    func streamsLog() async throws {
        let media = PeerCallMedia(engine: engine, clock: ImmediateClock(), log: log)
        await media.prepare(Call(id: UUID(), direction: .outgoing, handle: CallHandle("zebra-handle")))
        _ = await media.events()
        _ = await media.signals()
        let reader = Task { for await _ in await media.signals() {} }
        reader.cancel()
        await reader.value
        try #require(await eventually { sink.entries.contains { $0.message.contains("The signalling loop stopped") } })

        let category = "calls-rtc.media"
        expectEntry(.debug, category, "doesn't ring here: nothing to prepare")
        expectEntry(.debug, category, "Started a stream of media events: 1 open")
        expectEntry(.debug, category, "A signalling loop reads the signals, 0 waiting")
        expectEntry(.debug, category, "The signalling loop stopped: signals wait for the next")
        expectNothingPersonal()
    }

    @Test("A dropped call's recovery logs under calls-rtc.media")
    func recoveryLogs() async throws {
        let clock = ManualClock()
        let media = PeerCallMedia(engine: engine, policy: ICEPolicy(bundlesCandidates: false), clock: clock, log: log)
        let outgoing = Call(id: UUID(), direction: .outgoing, handle: CallHandle("zebra-handle"))
        try await media.start(outgoing)
        let connection = try #require(engine.connections.first)
        connection.emit(.connectionStateChanged(.connected))
        connection.emit(.connectionStateChanged(.disconnected))
        try #require(await eventually { connection.offers == [false, true] })
        connection.emit(.connectionStateChanged(.connected))
        try #require(await eventually { await media.recoveries.isEmpty })
        await media.stop(outgoing)

        let token = redactor.redact(outgoing.id)
        expectEntry(.info, "calls-rtc.media", "Call \(token) lost its connection: it recovers")
        expectEntry(.debug, "calls-rtc.media", "Call \(token) is back: it stops recovering")
        expectEntry(.warning, "rtc.session", "recovers, attempt 1: restart ICE")
        expectNothingPersonal()
    }

    @Test("Each logging type sets its category, and every source is listed")
    func everySourceIsAccountedFor() throws {
        for (path, category) in Self.categories {
            let source = try String(contentsOf: Self.sources.appending(path: path), encoding: .utf8)
            #expect(source.contains("category = \"\(category)\""), "\(path)")
        }
        let enumerator = FileManager.default.enumerator(at: Self.sources, includingPropertiesForKeys: nil)
        let base = Self.sources.standardizedFileURL.path() + "/"
        var unlisted: [String] = []
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "swift" else { continue }
            let path = String(url.standardizedFileURL.path().dropFirst(base.count))
            // A logging type's extensions write under its category.
            if Self.categories[path] == nil, !path.hasPrefix("Organisms/PeerCallMedia+") {
                unlisted.append(path)
            }
        }
        #expect(unlisted == [])
    }

    /// Expects an entry at `level` under `category` whose message holds `fragment`.
    func expectEntry(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(found, "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
                sourceLocation: sourceLocation)
    }

    /// Expects the test to have logged, and no message to show an address, a candidate line, a description's text, a
    /// handle or name the app passed in, or an identifier in the clear.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(!entries.isEmpty, sourceLocation: sourceLocation)
        let categories = Set(Self.categories.values).union(["rtc.session", "rtc.audio"])
        let forbidden = ["zebra", "2001:db8", "192.0.2", "candidate:", "typ ", "v=0", "opus", "a="]
        for entry in entries {
            #expect(categories.contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
            let message = entry.message.lowercased()
            for word in forbidden {
                #expect(!message.contains(word), "\(entry.message)", sourceLocation: sourceLocation)
            }
            let showsIdentifier = entry.message.matches(of: /[0-9a-fA-F]{8,}/).contains { run in
                run.output.contains(where: \.isLetter)
            }
            #expect(!showsIdentifier, "\(entry.message)", sourceLocation: sourceLocation)
        }
    }
}
