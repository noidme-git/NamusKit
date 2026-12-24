import Foundation
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// The lock over the app: what each state opens with, the passcode that unlocks and the wrong ones it counts, the
/// minute's wait after five, the sample's Face ID, the chats it covers, which take nothing while it shows and show as
/// they were once unlocked, its pad turned off while an unlock runs, what each state writes (never the passcode or a
/// digit typed), and its drawing in both directions and at the largest text size. The drawn states are drawn now, on
/// the real clock the pad reads: a lockout's minute outlasts a drawing.
@MainActor
struct LockPageTests {
    private static let now = SampleChats.moment

    /// What a log must never hold: the passcode, and the digits typed.
    private static let hidden = [AppLock.passcode, "58"]

    @Test("Each state opens with its digits typed, its wrong passcodes counted, and Face ID where it's offered")
    func states() {
        let locks = LockState.allCases.map { AppLock($0, now: Self.now) }
        #expect(locks.map(\.code.count) == [0, 2, 0, 0, 0])
        #expect(locks.map(\.failures) == [0, 0, 1, 5, 0])
        #expect(locks.map(\.offersBiometrics) == [true, true, true, true, false])
        #expect(locks.map(\.lockedUntil) == [nil, nil, nil, Self.now.addingTimeInterval(AppLock.lockout), nil])
        #expect(locks.allSatisfy { !$0.isUnlocked })
    }

    @Test("The passcode unlocks; a wrong one is counted and cleared, and says how many tries are left")
    func passcode() {
        var lock = AppLock(.passcode, now: Self.now)
        lock.code = "999999"
        let wrong = lock.checkPasscode(at: Self.now)
        #expect(!wrong)
        #expect(lock.failures == 1)
        #expect(lock.code.isEmpty)
        #expect(lock.attemptsLeft == 4)
        lock.code = AppLock.passcode
        let right = lock.checkPasscode(at: Self.now)
        #expect(right)
        #expect(lock.isUnlocked)
    }

    @Test("The fifth wrong passcode makes the pad wait a minute, after which five more tries are allowed")
    func lockout() {
        var lock = AppLock(.wrongPasscode, now: Self.now)
        for _ in 1...4 {
            lock.code = "999999"
            let unlocked = lock.checkPasscode(at: Self.now)
            #expect(!unlocked)
        }
        #expect(lock.failures == AppLock.attemptLimit)
        #expect(lock.lockedUntil == Self.now.addingTimeInterval(AppLock.lockout))
        #expect(AppLock.lockout == 60)
        #expect(lock.attemptsLeft == AppLock.attemptLimit)
    }

    @Test("The sample's Face ID: asked as the lock shows, it's cancelled, as when people look away; then it unlocks")
    func biometrics() throws {
        var lock = AppLock(.biometrics, now: Self.now)
        #expect(throws: CancellationError.self) {
            try lock.checkBiometrics()
        }
        #expect(!lock.isUnlocked)
        let unlocked = try lock.checkBiometrics()
        #expect(unlocked)
        #expect(lock.isUnlocked)
    }

    @Test("Each state locks as it's drawn, its pad waiting only once locked out, and nothing written holds a digit",
          arguments: LockState.allCases)
    func written(state: LockState) {
        let entries = PageChecks.entries(of: NavigationStack { LockPage(state: state, now: .now) })
        let written = PageChecks.written(entries, in: LockTemplateEvents.category)
        #expect(Array(written.prefix(2)) == [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "locked")
        ])
        let pad = PageChecks.written(entries, in: NumberPadEvents.category)
        #expect(pad.contains(Written(.debug, "lockChanged isLocked=true")) == (state == .lockedOut))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.hidden)
    }

    @Test("While it shows, the lock is drawn over the chats, which are there under it", arguments: LockState.allCases)
    func overTheChats(state: LockState) {
        let entries = PageChecks.entries(of: NavigationStack { LockPage(state: state, now: .now) })
        let chats = PageChecks.written(entries, in: ListTemplateEvents.category)
        #expect(chats.contains(Written(.notice, "appeared phase=loaded")))
        #expect(PageChecks.written(entries, in: LockTemplateEvents.category).contains(Written(.notice, "locked")))
    }

    /// A view as the tests see it: red while it takes what people do, blue once something around it turns it off.
    private struct EnabledProbe: View {
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            ComponentDirection.probe(isEnabled ? ComponentDirection.red : ComponentDirection.blue)
        }
    }

    @Test("While it shows, the chats under it take nothing people do; once it's unlocked, they take it again")
    func underTheLock() throws {
        let page = LockPage(state: .passcode, now: .now).body
        #expect(PageChecks.stored(UnderTheLock.self, in: page).map(\.isLocked) == [true])
        for isLocked in [true, false] {
            let probe = EnabledProbe().modifier(UnderTheLock(isLocked: isLocked)).frame(width: 60, height: 30)
            let pixels = try ComponentDirection.draw(probe, in: .solid, direction: .leftToRight)
            #expect((pixels.centreColumn(of: ComponentDirection.blue) != nil) == isLocked)
            #expect((pixels.centreColumn(of: ComponentDirection.red) != nil) == !isLocked)
        }
    }

    @Test("Once Face ID unlocks, the lock goes and the chats under it show as they were, drawn since the lock showed")
    func unlocking() async throws {
        let log = ComponentLog()
        func page(_ phase: ScenePhase) -> some View {
            NavigationStack { LockPage(state: .biometrics, now: .now) }
                .frame(width: PhoneScreen.width, height: PhoneScreen.height)
                .environment(\.scenePhase, phase)
                .log(log.log)
        }
        let stage = Stage(page(.background))
        func move(to phase: ScenePhase) async {
            stage.show(page(phase))
            await settle()
            stage.show(page(phase))
            await settle()
        }
        // Asked as the app turns active, the sample's Face ID is cancelled; asked again on coming back, it unlocks.
        await move(to: .active)
        await move(to: .background)
        await move(to: .active)
        let lock = PageChecks.written(log.sink.entries, in: LockTemplateEvents.category)
        #expect(lock.contains(Written(.info, "unlocked method=biometrics")))
        #expect(lock.last == Written(.notice, "disappeared"))
        let chats = PageChecks.written(log.sink.entries, in: ListTemplateEvents.category).filter { $0.level == .notice }
        #expect(chats == [Written(.notice, "appeared phase=loaded")], "drawn once, and never taken away")
        let appeared = try #require(log.sink.entries.firstIndex {
            $0.category == ListTemplateEvents.category && $0.message == "appeared phase=loaded"
        })
        let unlocked = try #require(log.sink.entries.firstIndex {
            $0.category == LockTemplateEvents.category && $0.message == "unlocked method=biometrics"
        })
        #expect(appeared < unlocked, "the chats were under the lock before it unlocked")
    }

    @Test("While an unlock runs, the pad takes no digits: it's drawn turned off, as a pad that takes none is")
    func padWhileUnlocking() throws {
        func pad(isUnlocking: Bool) -> some View {
            LockPad(
                code: .constant(""),
                failures: 0,
                lockedUntil: nil,
                proxy: LockProxy(isUnlocking: isUnlocking, failedAttempts: 0) { _ in }
            )
            .frame(width: PhoneScreen.width, height: PhoneScreen.height)
        }
        let checking = try ComponentDirection.draw(pad(isUnlocking: true), in: .solid, direction: .leftToRight)
        let turnedOff = try ComponentDirection.draw(
            pad(isUnlocking: false).disabled(true),
            in: .solid,
            direction: .leftToRight
        )
        let taking = try ComponentDirection.draw(pad(isUnlocking: false), in: .solid, direction: .leftToRight)
        #expect(checking.matches(turnedOff))
        #expect(!checking.matches(taking))
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left", arguments: LockState.allCases)
    func draws(state: LockState) throws {
        try PhoneScreen.expectDraws(LockPage(state: state, now: .now))
    }

    @Test("At the largest text size the lock still draws inside a phone's screen, in both directions",
          arguments: [LockState.biometrics, .wrongPasscode, .lockedOut])
    func largestText(state: LockState) throws {
        try PhoneScreen.expectDraws(
            LockPage(state: state, now: .now).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("The lock is read as a modal container over the chats")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: LockPage(state: .biometrics, now: .now).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
        #expect(applied.contains(LockTemplateLook.cover))
    }
}
