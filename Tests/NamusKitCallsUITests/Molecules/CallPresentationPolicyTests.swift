import Foundation
import NamusKitCalls
import Testing
@testable import NamusKitCallsUI

@Suite("How and when a call shows")
struct CallPresentationPolicyTests {
    let policy = CallPresentationPolicy()

    // MARK: Which call

    @Test("With no calls, nothing shows")
    func noCalls() {
        let focus = CallPresentationPolicy.focus([])
        #expect(focus.shown == nil)
        #expect(focus.waiting == nil)
    }

    @Test("The call the person is on shows, with a call ringing here beside it waiting")
    func activeWithRinging() {
        let active = makeCall(.connected, connectedAt: 1)
        let ringing = makeCall(.incomingRinging, direction: .incoming, handle: ana)
        let focus = CallPresentationPolicy.focus([active, ringing])
        #expect(focus.shown?.id == active.id)
        #expect(focus.waiting?.id == ringing.id)
    }

    @Test("The call the person is on shows, with a call on hold beside it waiting")
    func activeWithHeld() {
        let held = makeCall(.held, connectedAt: 1)
        let active = makeCall(.outgoingRinging, handle: ana)
        let focus = CallPresentationPolicy.focus([held, active])
        #expect(focus.shown?.id == active.id)
        #expect(focus.waiting?.id == held.id)
    }

    @Test("A call ringing here shows ahead of one on hold, which waits")
    func ringingWithHeld() {
        let held = makeCall(.held, connectedAt: 1)
        let ringing = makeCall(.incomingRinging, direction: .incoming, handle: ana)
        let focus = CallPresentationPolicy.focus([held, ringing])
        #expect(focus.shown?.id == ringing.id)
        #expect(focus.waiting?.id == held.id)
    }

    @Test("A call on hold alone shows, with nothing waiting")
    func heldAlone() {
        let held = makeCall(.held, connectedAt: 1)
        let focus = CallPresentationPolicy.focus([held])
        #expect(focus.shown?.id == held.id)
        #expect(focus.waiting == nil)
    }

    @Test("Of two calls the person is on, the newer shows")
    func newestActive() {
        let older = makeCall(.connected, connectedAt: 1)
        let newer = makeCall(.connecting, handle: ana)
        #expect(CallPresentationPolicy.focus([older, newer]).shown?.id == newer.id)
    }

    // MARK: How

    @Test("A call ringing here takes the screen, unless it rings on the system's screen")
    func ringingHere() {
        let ringing = makeCall(.incomingRinging, direction: .incoming)
        #expect(policy.presentation(of: ringing, isMinimized: false) == .fullScreen)
        #expect(policy.presentation(of: ringing, isMinimized: true) == .fullScreen)
        let system = CallPresentationPolicy(ringsOnSystemScreen: true)
        #expect(system.presentation(of: ringing, isMinimized: false) == .hidden)
        #expect(system.presentation(of: makeCall(.connecting, direction: .incoming), isMinimized: false) == .fullScreen)
    }

    @Test("A live call shows full screen, or as a bar once minimized")
    func liveCalls() {
        for state in [CallState.outgoingRinging, .connecting, .connected, .reconnecting, .held] {
            let call = makeCall(state, connectedAt: 1)
            #expect(policy.presentation(of: call, isMinimized: false) == .fullScreen, "\(state)")
            #expect(policy.presentation(of: call, isMinimized: true) == .bar, "\(state)")
        }
    }

    @Test("A minimized video call that's through floats as a tile; before then, or without tiles, it's a bar")
    func videoTile() {
        #expect(policy.presentation(of: makeCall(.connected, hasVideo: true), isMinimized: true) == .tile)
        #expect(policy.presentation(of: makeCall(.connecting, hasVideo: true), isMinimized: true) == .bar)
        #expect(policy.presentation(of: makeCall(.reconnecting, hasVideo: true), isMinimized: true) == .bar)
        let noTiles = CallPresentationPolicy(minimizesVideoToTile: false)
        #expect(noTiles.presentation(of: makeCall(.connected, hasVideo: true), isMinimized: true) == .bar)
    }

    @Test("A call's end shows where the call did; no call, or one that hasn't started, shows nothing")
    func endedAndNone() {
        let ended = makeCall(.ended(.hungUp), connectedAt: 1, endedAt: 5)
        #expect(policy.presentation(of: ended, isMinimized: false) == .fullScreen)
        #expect(policy.presentation(of: ended, isMinimized: true) == .bar)
        #expect(policy.presentation(of: nil, isMinimized: false) == .hidden)
        #expect(policy.presentation(of: makeCall(.idle), isMinimized: false) == .hidden)
    }

    // MARK: How long the end shows

    @Test("A hang-up's end goes after its display time; one that says why stays, or goes from a bar after its own")
    func displayDurations() {
        let policy = CallPresentationPolicy(hangUpDisplayDuration: .seconds(1), reasonDisplayDuration: .seconds(3))
        let hangUp = CallEnding(reason: .hungUp, direction: .outgoing, duration: .seconds(20))
        #expect(policy.displayDuration(of: hangUp, isMinimized: false) == .seconds(1))
        #expect(policy.displayDuration(of: hangUp, isMinimized: true) == .seconds(1))
        let noAnswer = CallEnding(reason: .unanswered, direction: .outgoing)
        #expect(policy.displayDuration(of: noAnswer, isMinimized: false) == nil)
        #expect(policy.displayDuration(of: noAnswer, isMinimized: true) == .seconds(3))
    }

    @Test("The defaults ring in the app, keep names off the system's screen, tile video, and wait 8 seconds")
    func defaults() {
        #expect(policy.ringsOnSystemScreen == false)
        #expect(policy.showsNamesOnSystemScreen == false)
        #expect(policy.minimizesVideoToTile)
        #expect(policy.stillConnectingDelay == .seconds(8))
        #expect(policy.hangUpDisplayDuration == .seconds(1))
        #expect(policy.reasonDisplayDuration == .seconds(2))
    }
}
