import NamusKitUI
import SwiftUI

/// The states the lock over the app is shown in: Face ID offered over the pad; two digits typed; a wrong passcode,
/// with the tries left; the pad waiting a minute after five wrong; and a device without Face ID, the pad alone.
enum LockState: PageState {
    case biometrics
    case passcode
    case wrongPasscode
    case lockedOut
    case passcodeOnly

    static let gallery = LockState.biometrics
}

/// The app's lock as the page keeps it: the digits typed, the wrong passcodes counted, when the pad may be used again,
/// whether the device offers Face ID, and whether the app is unlocked. Its checks stand for the app's and the system's.
struct AppLock: Equatable {
    /// The sample's passcode.
    static let passcode = "582947"
    /// How many wrong passcodes in a row make the pad wait.
    static let attemptLimit = 5
    /// How long the pad waits after them.
    static let lockout: TimeInterval = 60

    /// The digits typed.
    var code = ""
    /// How many wrong passcodes were typed.
    private(set) var failures = 0
    /// When the pad takes digits again after too many wrong passcodes; nil while it takes them.
    private(set) var lockedUntil: Date?
    /// Whether the device offers Face ID.
    let offersBiometrics: Bool
    /// Whether the app is unlocked.
    private(set) var isUnlocked = false
    /// Whether the sample's Face ID was asked already.
    private var hasAskedForBiometrics = false

    /// The lock in `state`, its wait measured from `now`.
    init(_ state: LockState, now: Date) {
        offersBiometrics = state != .passcodeOnly
        switch state {
        case .biometrics, .passcodeOnly:
            break
        case .passcode:
            code = String(Self.passcode.prefix(2))
        case .wrongPasscode:
            failures = 1
        case .lockedOut:
            failures = Self.attemptLimit
            lockedUntil = now.addingTimeInterval(Self.lockout)
        }
    }

    /// How many more wrong passcodes make the pad wait.
    var attemptsLeft: Int {
        Self.attemptLimit - failures % Self.attemptLimit
    }

    /// Checks the passcode typed at `now`: the right one unlocks; a wrong one is counted and cleared, and every
    /// fifth in a row makes the pad wait a minute.
    mutating func checkPasscode(at now: Date) -> Bool {
        guard code == Self.passcode else {
            code = ""
            failures += 1
            if failures.isMultiple(of: Self.attemptLimit) {
                lockedUntil = now.addingTimeInterval(Self.lockout)
            }
            return false
        }
        isUnlocked = true
        return true
    }

    /// The sample's Face ID: asked as the lock shows, it's cancelled, as when people look away, and throws as the
    /// system's prompt does then; asked again, it knows them and unlocks.
    mutating func checkBiometrics() throws -> Bool {
        guard hasAskedForBiometrics else {
            hasAskedForBiometrics = true
            throw CancellationError()
        }
        isUnlocked = true
        return true
    }
}

/// The lock over the app as it opens, here over the chats: Face ID first, where the device offers it, then the
/// passcode pad, which counts wrong passcodes, says how many tries are left and waits a minute after five. While it
/// shows, it covers the chats, which take nothing a person does, and hides the bar above them; once unlocked, the lock
/// goes and the chats show as they were.
///
/// It draws the chats, then fills the lock template over them with a ``NumberPad`` that checks the passcode once every
/// digit is in and takes no digits while an unlock runs, the template's Face ID button where the device offers it,
/// and a note under the pad with the tries left. The sample's Face ID is cancelled as the lock shows, as when people
/// look away, and unlocks when asked again.
struct LockPage: View {
    @State private var lock: AppLock

    /// The lock in `state`, its wait measured from `now`. The state sets the page up once, as it opens; the shell draws
    /// a state it switches to afresh, with `.id(state)`.
    init(state: LockState, now: Date = .now) {
        _lock = State(initialValue: AppLock(state, now: now))
    }

    var body: some View {
        ZStack {
            InboxPage(state: .gallery)
                .modifier(UnderTheLock(isLocked: !lock.isUnlocked))
            if !lock.isUnlocked {
                LockTemplate { proxy in
                    LockPad(code: $lock.code, failures: lock.failures, lockedUntil: lock.lockedUntil, proxy: proxy)
                } brand: {
                    LockBrand(offersBiometrics: lock.offersBiometrics)
                } biometrics: {
                    if lock.offersBiometrics {
                        Label(String("Unlock with Face ID"), systemImage: "faceid")
                    }
                } note: { _ in
                    note
                } unlock: { method in
                    try unlock(with: method)
                }
            }
        }
    }

    /// Under the pad, after a wrong passcode: how many tries are left before it waits. While it waits, the pad says so.
    @ViewBuilder
    private var note: some View {
        if !lock.failures.isMultiple(of: AppLock.attemptLimit) {
            let left = lock.attemptsLeft
            Text(verbatim: left == 1
                ? "1 try left before you have to wait a minute."
                : "\(left) tries left before you have to wait a minute.")
                .textRole(.secondary)
        }
    }

    /// Checks `method` as the lock does: the passcode typed, or the sample's Face ID.
    private func unlock(with method: UnlockMethod) throws -> Bool {
        switch method {
        case .passcode:
            lock.checkPasscode(at: .now)
        case .biometrics:
            try lock.checkBiometrics()
        }
    }
}

/// The lock's passcode pad, as the page fills the template's pad with it: it asks the lock to check the passcode once
/// every digit is in, and takes no digits while an unlock runs, as ``LockProxy/isUnlocking`` asks of a pad.
struct LockPad: View {
    /// The digits typed.
    @Binding var code: String
    /// How many wrong passcodes the lock counted, which the pad shows as its refusals.
    let failures: Int
    /// When the pad takes digits again after too many wrong passcodes; nil while it takes them.
    let lockedUntil: Date?
    /// The template's proxy: whether an unlock runs, and the unlock with the passcode.
    let proxy: LockProxy

    var body: some View {
        NumberPad(code: $code, length: AppLock.passcode.count, rejections: failures, lockedUntil: lockedUntil)
            .disabled(proxy.isUnlocking)
            .onChange(of: code) { _, code in
                if code.count == AppLock.passcode.count {
                    proxy.unlock(with: .passcode)
                }
            }
    }
}

/// The app under the lock while it shows. The template takes every touch and keeps VoiceOver inside it; the app takes
/// the rest away itself: it's turned off, so a keyboard's focus, Switch Control and Voice Control act on none of it,
/// and its bar is hidden, so the lock covers the whole screen: the navigation bar on iOS, the window's toolbar on
/// macOS. Once unlocked, the app takes what people do again and its bar comes back. The gallery's switchers sit outside
/// the app, under its navigation, and stay.
struct UnderTheLock: ViewModifier {
    /// Whether the lock shows over the app.
    let isLocked: Bool

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .disabled(isLocked)
            .toolbarVisibility(isLocked ? .hidden : .automatic, for: .navigationBar)
        #else
        content
            .disabled(isLocked)
            .toolbarVisibility(isLocked ? .hidden : .automatic, for: .windowToolbar)
        #endif
    }
}

/// What the lock says over its pad: that the chats are locked, and how to open them.
private struct LockBrand: View {
    let offersBiometrics: Bool

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: theme.spacing.small) {
            IconTile(Icon(systemImage: "lock.fill"), fill: .accent)
            Text(verbatim: "Your chats are locked")
                .textRole(.title)
                .viewAccessibility(ViewAccessibility(traits: .isHeader))
            Text(verbatim: offersBiometrics ? "Use Face ID or enter your passcode." : "Enter your passcode.")
                .textRole(.secondary)
        }
        .multilineTextAlignment(.center)
    }
}

#Preview("Lock") {
    PagePreview(.lock) { (state: LockState) in
        LockPage(state: state)
    }
}
