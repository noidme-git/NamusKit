import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The lock template: how an unlock starts and ends and what each writes, the failed attempts it counts, what its proxy
/// does, that it covers what's behind it in every theme and keeps VoiceOver from reaching it, its unlock button, and
/// its layout in both directions and at the largest text size.
@MainActor
struct LockTemplateTests {
    typealias Written = LogCoverageTests.Written

    @Test("An accepted unlock writes how; a refused or cancelled one writes nothing here; a failed one its error")
    func runs() async {
        let log = ComponentLog()
        let events = LockTemplateEvents(log: log.log)
        let accepted = await LockTemplateLook.run(.passcode, events: events) { _ in true }
        let refused = await LockTemplateLook.run(.biometrics, events: events) { _ in false }
        let cancelled = await LockTemplateLook.run(.biometrics, events: events) { _ in throw CancellationError() }
        let failed = await LockTemplateLook.run(.biometrics, events: events) { _ in
            throw LockTestFailure.unavailable
        }
        #expect(accepted == .unlocked)
        #expect(refused == .refused)
        #expect(cancelled == .cancelled)
        #expect(failed == .failed)
        #expect(log.written == [
            Written(.info, "unlocked method=passcode"),
            Written(.error, "unlockFailed method=biometrics error=LockTestFailure.unavailable")
        ])
    }

    @Test("A refused unlock counts one more failed attempt and writes the count at warning; no other ending counts")
    func countsFailedAttempts() {
        let log = ComponentLog()
        let events = LockTemplateEvents(log: log.log)
        #expect(LockTemplateLook.failures(after: .refused, from: 0, events: events) == 1)
        #expect(LockTemplateLook.failures(after: .refused, from: 1, events: events) == 2)
        #expect(LockTemplateLook.failures(after: .unlocked, from: 2, events: events) == 2)
        #expect(LockTemplateLook.failures(after: .cancelled, from: 2, events: events) == 2)
        #expect(LockTemplateLook.failures(after: .failed, from: 2, events: events) == 2)
        #expect(log.written == [
            Written(.warning, "failedAttempt count=1"),
            Written(.warning, "failedAttempt count=2")
        ])
    }

    @Test("A tap starts an unlock and writes it, asking as the lock shows isn't a tap, and none starts while one runs")
    func starts() {
        let log = ComponentLog()
        let events = LockTemplateEvents(log: log.log)
        #expect(LockTemplateLook.start(.biometrics, isTapped: true, isUnlocking: false, events: events))
        #expect(LockTemplateLook.start(.biometrics, isTapped: false, isUnlocking: false, events: events))
        #expect(!LockTemplateLook.start(.passcode, isTapped: true, isUnlocking: true, events: events))
        #expect(log.written == [Written(.info, "unlockTapped method=biometrics")])
    }

    @Test("The events write locking at notice, taps and unlocks at info, failed attempts at warning, failures at error")
    func entries() {
        let log = ComponentLog()
        let events = LockTemplateEvents(log: log.log)
        events.locked()
        events.unlockTapped(.passcode)
        events.unlocked(.biometrics)
        events.failedAttempt(count: 3)
        events.unlockFailed(.passcode, LockTestFailure.unavailable)
        #expect(log.written == [
            Written(.notice, "locked"),
            Written(.info, "unlockTapped method=passcode"),
            Written(.info, "unlocked method=biometrics"),
            Written(.warning, "failedAttempt count=3"),
            Written(.error, "unlockFailed method=passcode error=LockTestFailure.unavailable")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == LockTemplateEvents.category })
        #expect(log.sink.entries.allSatisfy { LogCoverageTests.hasEntryShape($0.message) })
    }

    @Test("Drawn under a log, it writes that it locked as it shows, never the app's words")
    func drawnLocked() {
        let log = ComponentLog()
        _ = Stage(
            LockTemplate { _ in
                Text(verbatim: LogCoverageTests.appText)
            } brand: {
                Text(verbatim: LogCoverageTests.appText)
            } note: { _ in
                Text(verbatim: LogCoverageTests.appText)
            } unlock: { _ in false }
            .frame(width: 390, height: 640)
            .log(log.log)
        )
        let written = log.sink.entries.filter { $0.category == LockTemplateEvents.category }
        #expect(written.map(Written.init) == [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "locked")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("Its proxy starts no unlock until asked, counts no failure yet, and writes a passcode's unlock as a tap")
    func proxyUnlocks() throws {
        let log = ComponentLog()
        let kept = KeptLockProxy()
        _ = Stage(
            LockTemplate { lock in
                kept.keep(lock)
            } unlock: { _ in false }
            .frame(width: 390, height: 640)
            .log(log.log)
        )
        let lock = try #require(kept.proxy)
        #expect(!lock.isUnlocking)
        #expect(lock.failedAttempts == 0)
        lock.unlock(with: .passcode)
        let written = log.sink.entries.filter { $0.category == LockTemplateEvents.category }
        #expect(written.map(Written.init).last == Written(.info, "unlockTapped method=passcode"))
    }

    @Test("It covers what's behind it in every theme, so nothing of the app shows", arguments: Theme.Family.allCases)
    func covers(family: Theme.Family) throws {
        let covered = ZStack {
            Color(ComponentDirection.red)
            LockTemplate { _ in
                Text(verbatim: "Enter passcode")
            } unlock: { _ in false }
        }
        .frame(width: 390, height: 640)
        let behind = try ComponentDirection.centre(
            of: ComponentDirection.red,
            in: covered,
            family: family,
            direction: .leftToRight
        )
        #expect(behind == nil)
    }

    @Test("VoiceOver reads it as a modal container, so it never reaches the app behind it")
    func isModal() {
        let applied = AppliedAccessibilityReading.values(
            in: LockTemplate { _ in
                Text(verbatim: "Enter passcode")
            } unlock: { _ in false }
            .frame(width: 390, height: 640)
        )
        #expect(LockTemplateLook.cover.traits.contains(.isModal))
        #expect(LockTemplateLook.cover.element == .container)
        #expect(applied.contains(LockTemplateLook.cover))
    }

    @Test("Where the app offers biometrics, it draws an unlock button in the app's words; where it doesn't, none")
    func unlockButton() throws {
        func lock(offersBiometrics: Bool) -> some View {
            LockTemplate { _ in
                ComponentDirection.probe(ComponentDirection.blue)
            } biometrics: {
                if offersBiometrics {
                    ComponentDirection.probe(ComponentDirection.red)
                }
            } unlock: { _ in false }
            .frame(width: 390, height: 640)
        }
        let offered = try ComponentDirection.centre(
            of: ComponentDirection.red,
            in: lock(offersBiometrics: true),
            family: .solid,
            direction: .leftToRight
        )
        #expect(offered != nil)
        let pad = try ComponentDirection.centre(
            of: ComponentDirection.blue,
            in: lock(offersBiometrics: false),
            family: .solid,
            direction: .leftToRight
        )
        #expect(pad != nil)
    }

    @Test(
        "The pad's parts lead: its first is on the left, or on the right right to left",
        arguments: ComponentDirection.directions
    )
    func padLeads(direction: LayoutDirection) throws {
        let lock = LockTemplate { _ in
            HStack {
                ComponentDirection.probe(ComponentDirection.red)
                Spacer()
                ComponentDirection.probe(ComponentDirection.blue)
            }
        } unlock: { _ in false }
        .frame(width: 390, height: 640)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: lock,
            family: .solid,
            direction: direction
        )
    }

    @Test("At the largest text size its brand, button, pad and note scroll inside the screen")
    func largestText() throws {
        let lock = LockTemplate { _ in
            Text(verbatim: "1 2 3 · 4 5 6 · 7 8 9 · 0")
        } brand: {
            Text(verbatim: "Locked")
        } biometrics: {
            Label(String("Unlock with Face ID"), systemImage: "faceid")
        } note: { _ in
            Text(verbatim: "3 attempts left before the app waits a minute")
        } unlock: { _ in false }
        .environment(\.dynamicTypeSize, .accessibility5)
        try ComponentDirection.expectDraws(lock, width: 390, height: 640, family: .solid, direction: .leftToRight)
    }
}

/// Why a test's unlock failed.
enum LockTestFailure: Error {
    case unavailable
}

/// The proxy a test's lock gave its pad.
@MainActor
final class KeptLockProxy {
    /// The proxy the pad was last given.
    var proxy: LockProxy?

    /// Keeps `proxy`, and returns nothing to draw.
    func keep(_ proxy: LockProxy) -> EmptyView {
        self.proxy = proxy
        return EmptyView()
    }
}
