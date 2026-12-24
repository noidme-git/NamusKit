import Foundation
import NamusKitCalls
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitCallsUI

/// Every operation of the call screen and the calls list that changes what shows, decides, is told something or fails
/// writes to the log it's given: under "calls-ui.screen" or "calls-ui.history", at the level docs/KITS.md sets, and
/// never with a name, a handle, or an identifier in the clear.
///
/// The tests write "zebra" into every handle and name, and check that no entry shows it, or a run of hex digits as long
/// as part of a call's identifier. They drive the models, organisms, so they sit with the organisms.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let screen = "calls-ui.screen"
    let history = "calls-ui.history"

    /// The log every logged part is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    /// The token an identifier is written as.
    func token(_ identifier: some CustomStringConvertible) -> String {
        redactor.redact(identifier)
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
        #expect(
            found,
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    /// Expects the test to have logged, every entry to be under one of the kit's categories, and no message to show a
    /// handle or a name, or a run of hex digits as long as part of an identifier in the clear.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        let categories = Set(LogCoverage.categories.values)
        for entry in entries {
            #expect(categories.contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
            let isPersonal = entry.message.lowercased().contains("zebra")
            #expect(isPersonal == false, "\(entry.message)", sourceLocation: sourceLocation)
            // A redacted token holds six hex digits; an identifier in the clear shows more in a row, with a letter
            // among them, which a number, such as a count or a duration, never has.
            let showsIdentifier = entry.message.matches(of: /[0-9a-fA-F]{8,}/).contains { run in
                run.output.contains(where: \.isLetter)
            }
            #expect(showsIdentifier == false, "\(entry.message)", sourceLocation: sourceLocation)
        }
    }

    // MARK: The call screen

    @Test("The person's actions write at info, what the screen decided at debug, and how it shows at notice")
    func screenActions() async throws {
        let policy = CallControlPolicy(allowsVideo: true, maximumOtherParticipants: 3)
        let app = await Harness(controlPolicy: policy, log: log)
        await app.model.startCall(to: sam, hasVideo: true)
        let call = try #require(app.center.calls.first)
        #expect(await app.waitUntilShown(call.id, .outgoingRinging))
        app.model.reportRinging(call.id)
        app.center.reportAnswered(call.id)
        app.center.reportConnected(call.id)
        #expect(await app.waitUntilShown(call.id, .connected))
        app.model.setMuted(true)
        await app.model.setSpeakerOn(true)
        await app.model.flipCamera()
        await app.model.setCameraOn(false)
        await app.model.addParticipant(ana)
        app.model.reportParticipant(.joined, for: ana, in: call.id)
        app.model.reportParticipant(.muted(true), for: ana, in: call.id)
        app.model.reportParticipant(.left, for: ana, in: call.id)
        app.model.minimize()
        app.model.restore()
        app.model.end()
        #expect(await app.waitUntilEndShows())
        app.clock.advance(by: .seconds(1))
        #expect(await eventually { app.model.presentation == .hidden })

        let id = token(call.id)
        expectEntry(.info, screen, "Starting a video call to \(token(sam.value))")
        expectEntry(.info, screen, "Started call \(id)")
        expectEntry(.debug, screen, "The camera is on in call \(id)")
        expectEntry(.notice, screen, "The call shows as full screen")
        expectEntry(.debug, screen, "Shows call \(id)")
        expectEntry(.debug, screen, "Call \(id) rings at the other end")
        expectEntry(.debug, screen, "Call \(id) shows connected")
        expectEntry(.info, screen, "Muting call \(id)")
        expectEntry(.info, screen, "Moving the sound of call \(id) to the speaker")
        expectEntry(.info, screen, "Switching to the back camera in call \(id)")
        expectEntry(.info, screen, "Turning the camera off in call \(id)")
        expectEntry(.info, screen, "Adding \(token(ana.value)) to call \(id)")
        expectEntry(.debug, screen, "Asked \(token(ana.value)) to join call \(id)")
        expectEntry(.debug, screen, "\(token(ana.value)) in call \(id): joined")
        expectEntry(.debug, screen, "\(token(ana.value)) in call \(id): muted")
        expectEntry(.debug, screen, "\(token(ana.value)) left call \(id)")
        expectEntry(.info, screen, "Minimized the call screen")
        expectEntry(.notice, screen, "The call shows as tile")
        expectEntry(.info, screen, "Returned to the call screen")
        expectEntry(.info, screen, "Ending call \(id)")
        expectEntry(.debug, screen, "Shows the end of call \(id): ended(hungUp)")
        expectEntry(.debug, screen, "The end of call \(id) has shown its time")
        expectEntry(.notice, screen, "The call shows as hidden")
        expectEntry(.debug, screen, "Shows no call")
        expectNothingPersonal()
    }

    @Test("What the app hears writes at debug; a weak connection at warning, and its recovery at notice")
    func screenReports() async throws {
        let app = await Harness(log: log)
        let call = try await app.connectedCall()
        #expect(await app.waitUntilShown(call.id, .connected))
        #expect(await app.report(.bluetooth, available: [.receiver, .speaker, .bluetooth]))
        app.model.reportCameraOn(true, for: call.id)
        app.model.reportCameraOn(true, for: UUID())
        app.model.reportConnectionQuality(.poor, for: call.id)
        for _ in 0..<3 {
            app.model.reportConnectionQuality(.good, for: call.id)
        }
        for _ in 0..<3 {
            app.model.reportConnection(roundTrip: .milliseconds(300), packetLoss: 0, for: call.id)
        }
        app.model.reportConnection(roundTrip: nil, packetLoss: nil, for: call.id)
        app.model.reportConnectionQuality(.good, for: UUID())
        app.model.reportRinging(call.id)
        app.model.reportParticipant(.muted(true), for: stranger, in: call.id)
        app.model.reportParticipant(.left, for: sam, in: call.id)
        app.model.reportParticipant(.joined, for: lee, in: call.id)
        app.model.directory = TestDirectory()

        let id = token(call.id)
        expectEntry(.debug, screen, "The sound goes to the bluetooth, of 3 outputs")
        expectEntry(.debug, screen, "The camera turned on in call \(id)")
        expectEntry(.debug, screen, "isn't live: its camera turning on changes nothing")
        expectEntry(.warning, screen, "The connection of call \(id) is weak")
        expectEntry(.notice, screen, "The connection of call \(id) is back: good")
        expectEntry(.debug, screen, "The connection of call \(id) is fair")
        expectEntry(.debug, screen, "A reading of call \(id)'s connection measured nothing")
        expectEntry(.debug, screen, "isn't live: its connection's reading changes nothing")
        expectEntry(.debug, screen, "Call \(id) isn't ringing out")
        expectEntry(.debug, screen, "\(token(stranger.value)) isn't on call \(id): muted ignored")
        expectEntry(.debug, screen, "The person call \(id) is with doesn't leave it")
        expectEntry(.debug, screen, "\(token(lee.value)) joined call \(id) without being added here")
        expectEntry(.debug, screen, "The people's names and pictures changed")
        expectNothingPersonal()
    }

    @Test("Refused and late actions write at warning; failures at error")
    func screenFailures() async throws {
        let app = await Harness(log: log)
        await app.model.answer()
        app.model.decline()
        app.model.end()
        app.model.swapCalls()
        await app.model.callAgain()
        let ringing = try await app.ring()
        #expect(await app.waitUntilShown(ringing.id, .incomingRinging))
        app.model.setMuted(true)
        app.model.decline()
        #expect(await app.waitUntilEndShows())
        let next = try await app.connectedCall()
        #expect(await app.waitUntilShown(next.id, .connected))
        app.media.fail(output: true)
        await app.model.setSpeakerOn(true)
        await app.model.selectAudioOutput(.car)
        #expect(await app.report(.speaker, available: [.speaker]))
        await app.model.setSpeakerOn(false)
        app.model.fail(.end, CallError.callNotFound, call: next.id)
        await app.model.startCall(to: ana)
        app.model.dismissFailure()

        let id = token(next.id)
        expectEntry(.warning, screen, "Nothing rings here to answer")
        expectEntry(.warning, screen, "Nothing rings here to decline")
        expectEntry(.warning, screen, "No call to end")
        expectEntry(.warning, screen, "No call on hold to swap to")
        expectEntry(.warning, screen, "No call's end shows to call again from")
        expectEntry(.warning, screen, "Didn't mute or unmute: CallScreenError.notAllowed mute")
        expectEntry(.info, screen, "Declining call \(token(ringing.id))")
        expectEntry(.error, screen, "Couldn't move the sound for call \(id): ScriptedMediaService.Failure")
        expectEntry(.warning, screen, "Didn't move the sound: CallScreenError.outputUnavailable car")
        expectEntry(.warning, screen, "The sound has nowhere to go but the speaker")
        expectEntry(.warning, screen, "Couldn't end for call \(id), which is over: CallError.callNotFound")
        expectEntry(.error, screen, "Couldn't start a call: CallError.busy")
        expectEntry(.debug, screen, "The failure was dismissed")
        expectNothingPersonal()
    }

    @Test("Following, stopping and the screen's own timers write at debug")
    func screenFollowing() async throws {
        let app = await Harness(log: log, startsModel: false)
        await app.model.start()
        await app.model.start()
        let call = try await app.dial()
        app.center.reportAnswered(call.id)
        #expect(await app.waitUntilShown(call.id, .connecting))
        app.clock.advance(by: .seconds(8))
        #expect(await eventually { app.model.status == .stillConnecting })
        app.model.minimize()
        app.model.restore()
        app.model.restore()
        app.model.close()
        app.model.stop()

        expectEntry(.debug, screen, "Following the calls: 0 under way")
        expectEntry(.debug, screen, "Follows the calls already")
        expectEntry(.debug, screen, "Call \(token(call.id)) is still connecting after 8.0 seconds")
        expectEntry(.debug, screen, "Call \(token(call.id)) shows still connecting")
        expectEntry(.debug, screen, "The call screen isn't minimized")
        expectEntry(.debug, screen, "No call's end shows to close")
        expectEntry(.debug, screen, "Stopped following the calls")
        expectNothingPersonal()
    }

    @Test("A call turned away before the screen had it, and an end that stays, write at debug")
    func screenEnds() async throws {
        let app = await Harness(log: log)
        let active = try await app.dial()
        #expect(await app.waitUntilShown(active.id, .outgoingRinging))
        await #expect(throws: CallError.busy) { try await app.ring() }
        app.center.reportEnded(active.id, reason: .remoteDeclined)
        #expect(await app.waitUntilEndShows())
        app.model.close()

        expectEntry(.debug, screen, "ended before the screen had it: ended(busy)")
        expectEntry(.debug, screen, "The end of call \(token(active.id)) stays until it's closed")
        expectEntry(.info, screen, "Closed the end of call \(token(active.id))")
        expectNothingPersonal()
    }

    @Test("Actions that wait on the app's media write at debug what they ignore and drop")
    func screenWaitingActions() async throws {
        let service = SuspendingMediaService()
        let app = await Harness(log: log, service: service)
        let call = try await app.connectedCall(hasVideo: true)
        #expect(await app.waitUntilShown(call.id, .connected))
        app.model.reportCameraOn(true, for: call.id)
        let flipping = Task { await app.model.flipCamera() }
        await service.waitForRequests(1)
        await app.model.flipCamera()
        service.finishAll()
        await flipping.value
        await app.model.setSpeakerOn(false)
        let turning = Task { await app.model.setCameraOn(false) }
        await service.waitForRequests(2)
        try app.center.end(call.id)
        service.finishAll()
        await turning.value
        let ringing = try await app.ring(hasVideo: true)
        #expect(await app.waitUntilShown(ringing.id, .incomingRinging))
        await app.model.answer(withCamera: false)
        app.model.stop()
        try app.center.end(ringing.id)
        await app.model.start()

        let id = token(call.id)
        expectEntry(
            .debug, screen, "The flipCamera control's last action in call \(id) is still under way: this one is ignored"
        )
        expectEntry(.debug, screen, "The sound isn't on the speaker: it stays on the receiver")
        expectEntry(.debug, screen, "Call \(id) ended while turning the camera: what it did is dropped")
        expectEntry(.debug, screen, "Call \(id) is over: the camera is off")
        expectEntry(.debug, screen, "Answered video call \(token(ringing.id)) with the camera off")
        expectEntry(.debug, screen, "Forgot 1 calls that ended while the screen was stopped")
        expectNothingPersonal()
    }
}

// MARK: - Media failing as a call ends

extension LogCoverageTests {
    @Test("A route and a flip that fail as their call ends write at debug that they're dropped")
    func screenMediaFailsAfterEnd() async throws {
        let service = SuspendingMediaService()
        let app = await Harness(log: log, service: service)
        let call = try await app.connectedCall(hasVideo: true)
        #expect(await app.waitUntilShown(call.id, .connected))
        app.model.reportCameraOn(true, for: call.id)
        let moving = Task { await app.model.setSpeakerOn(true) }
        await service.waitForRequests(1)
        let flipping = Task { await app.model.flipCamera() }
        await service.waitForRequests(2)
        app.center.reportEnded(call.id, reason: .remoteHungUp)
        service.failAll()
        await moving.value
        await flipping.value

        let id = token(call.id)
        #expect(app.model.failure == nil)
        expectEntry(.debug, screen, "Call \(id) ended while moving the sound: what it did is dropped")
        expectEntry(.debug, screen, "Call \(id) ended while switching cameras: what it did is dropped")
        #expect(sink.entries.contains { $0.message.hasPrefix("Couldn't") } == false)
        expectNothingPersonal()
    }
}

// MARK: - Following stopped

extension LogCoverageTests {
    @Test("A change on its way as the screen stops following is dropped, at debug")
    func screenDropsAfterStop() async throws {
        let app = await Harness(log: log)
        let call = try await app.dial()
        #expect(await app.waitUntilShown(call.id, .outgoingRinging))
        app.model.stop()
        await app.model.start()
        app.center.reportAnswered(call.id)
        app.model.stop()
        await settle()

        expectEntry(.debug, screen, "An update came after following stopped: it's dropped")
        expectNothingPersonal()
    }
}
