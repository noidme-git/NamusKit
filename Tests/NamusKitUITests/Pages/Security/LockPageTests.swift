import Foundation
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The lock over the app: what each state opens with, the passcode that unlocks and the wrong ones it counts, the
/// minute's wait after five, the sample's Face ID, what each state writes (never the passcode or a digit typed), and
/// its drawing in both directions and at the largest text size.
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

    @Test("Each state locks as it's drawn, and nothing written carries the passcode or a digit",
          arguments: LockState.allCases)
    func written(state: LockState) {
        let entries = PageChecks.entries(of: NavigationStack { LockPage(state: state, now: Self.now) })
        let written = PageChecks.written(entries, in: LockTemplateEvents.category)
        #expect(Array(written.prefix(2)) == [
            LogCoverageTests.Written(.notice, "appeared phase=loaded"),
            LogCoverageTests.Written(.notice, "locked")
        ])
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.hidden)
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left", arguments: LockState.allCases)
    func draws(state: LockState) throws {
        try PageChecks.expectDraws(LockPage(state: state, now: Self.now))
    }

    @Test("At the largest text size the lock still draws inside a phone's screen, in both directions",
          arguments: [LockState.biometrics, .wrongPasscode])
    func largestText(state: LockState) throws {
        try PageChecks.expectDraws(
            LockPage(state: state, now: Self.now).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the lock as a modal container, so it never reaches the app behind it")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: LockPage(state: .biometrics, now: Self.now).frame(width: PageChecks.width, height: PageChecks.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
        #expect(applied.contains(LockTemplateLook.cover))
    }
}
