import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The lock template's own asking: for biometrics by itself, only once the app is active and once each time people
/// come back, never without a label to ask under, and the refusals it counts apart, by method.
extension LockTemplateTests {
    @Test("It asks by itself once the app is active, once each time people come back, never while an unlock runs")
    func asksByItself() {
        let phases: [(phase: ScenePhase, isUnlocking: Bool)] = [
            (.inactive, false),  // still coming to the front
            (.active, false),  // active: asks
            (.inactive, true),  // the system's prompt shows
            (.active, false),  // the prompt closed: not a return, so no loop
            (.inactive, false),
            (.background, false),
            (.inactive, false),
            (.active, false)  // back from the background: asks again
        ]
        var ask = LockTemplateLook.AutomaticAsk()
        let asked = phases.map { ask.asks(at: $0.phase, isUnlocking: $0.isUnlocking) }
        #expect(asked == [false, true, false, false, false, false, false, true])
        var whileUnlocking = LockTemplateLook.AutomaticAsk()
        let askedWhileUnlocking = whileUnlocking.asks(at: .active, isUnlocking: true)
        #expect(!askedWhileUnlocking, "an unlock already runs")
    }

    @Test("Drawn, it asks for biometrics only once the app is active, and again only after a trip to the background")
    func drawnAsksWhenActive() async {
        let asked = HeldValue<[UnlockMethod]>([])
        func lock(_ phase: ScenePhase) -> some View {
            LockTemplate { _ in
                Text(verbatim: "Enter passcode")
            } biometrics: {
                Text(verbatim: "Unlock with Face ID")
            } unlock: { method in
                asked.value.append(method)
                throw CancellationError()
            }
            .frame(width: 390, height: 640)
            .environment(\.scenePhase, phase)
        }
        let stage = Stage(lock(.background))
        func move(to phase: ScenePhase) async {
            stage.show(lock(phase))
            await settle()
            stage.show(lock(phase))
            await settle()
        }
        await move(to: .background)
        await move(to: .inactive)
        #expect(asked.value.isEmpty, "never before the app is active")
        await move(to: .active)
        #expect(asked.value == [.biometrics])
        await move(to: .inactive)
        await move(to: .active)
        #expect(asked.value == [.biometrics], "a prompt closing isn't coming back")
        await move(to: .background)
        await move(to: .inactive)
        await move(to: .active)
        #expect(asked.value == [.biometrics, .biometrics])
    }

    @Test("Drawn with its label behind an `if` that's false, it never asks for biometrics, though the app is active")
    func drawnNoLabelNoAsk() async {
        let asked = HeldValue<[UnlockMethod]>([])
        func lock(offersBiometrics: Bool) -> some View {
            LockTemplate { _ in
                Text(verbatim: "Enter passcode")
            } biometrics: {
                if offersBiometrics {
                    Text(verbatim: "Unlock with Face ID")
                }
            } unlock: { method in
                asked.value.append(method)
                return false
            }
            .frame(width: 390, height: 640)
            .environment(\.scenePhase, .active)
        }
        let stage = Stage(lock(offersBiometrics: false))
        await settle()
        stage.show(lock(offersBiometrics: false))
        await settle()
        #expect(asked.value.isEmpty)
    }

    @Test("Drawn, a refused face leaves the failed attempts at 0, written with its method; a refused passcode counts")
    func drawnRefusals() async throws {
        let log = ComponentLog()
        let kept = KeptLockProxy()
        func lock() -> some View {
            LockTemplate { lock in
                kept.keep(lock)
            } biometrics: {
                Text(verbatim: Written.appText)
            } unlock: { _ in false }
            .frame(width: 390, height: 640)
            .environment(\.scenePhase, .active)
            .log(log.log)
        }
        let stage = Stage(lock())
        func redraw() async {
            await settle()
            stage.show(lock())
            await settle()
            stage.show(lock())
        }
        await redraw()
        #expect(try #require(kept.proxy).failedAttempts == 0, "a face the app refused isn't a wrong passcode")
        try #require(kept.proxy).unlock(with: .passcode)
        await redraw()
        #expect(try #require(kept.proxy).failedAttempts == 1)
        let written = log.sink.entries.filter { $0.category == LockTemplateEvents.category }
        #expect(written.map(Written.init) == [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "locked"),
            Written(.warning, "failedAttempt method=biometrics count=1"),
            Written(.info, "unlockTapped method=passcode"),
            Written(.warning, "failedAttempt method=passcode count=1")
        ])
    }
}
