import NamusKitCore
import SwiftUI

/// The screen that covers an app while it's locked, until people unlock it with the device's biometrics or the app's
/// passcode.
///
/// It covers the whole app with the theme's opaque background, so nothing of the app shows through it, and it takes
/// every touch. In the middle of the screen, at the readable width, it draws the app's brand, a button that unlocks
/// with biometrics where the app offers them, the app's passcode pad, and a note under it. Biometrics come first: the
/// template asks for them once as the lock shows, and the button asks again; the pad is the fallback. Each part is a
/// slot the app fills or leaves out:
///
/// - `pad`: the app's passcode pad, such as a ``NumberPad``, given a ``LockProxy`` to unlock with once people have
///   typed the passcode, and with the failed attempts to show.
/// - `brand`: what the app is, above the rest, such as its icon and name.
/// - `biometrics`: the unlock button's label, naming the method in the app's words, such as "Unlock with Face ID" with
///   its symbol. Leave it out where the device or the app offers no biometrics: the template then draws no button and
///   asks for none.
/// - `note`: under the pad, given the proxy: how many attempts are left, or how long until people can try again, such
///   as a ``CountdownText``.
/// - `unlock`: the app's check of the method people chose: it asks the system for biometrics, or checks the passcode
///   people typed, and returns whether it unlocked. Throw a `CancellationError` where people cancelled the system's
///   prompt, which isn't a failed attempt.
///
/// ```swift
/// LockTemplate { lock in
///     NumberPad(code: $code, length: 6, rejections: lock.failedAttempts)
///         .onChange(of: code) { if code.count == 6 { lock.unlock(with: .passcode) } }
/// } brand: {
///     AppMark()
/// } biometrics: {
///     Label("Unlock with Face ID", systemImage: "faceid")
/// } note: { _ in
///     LockoutNote(until: security.lockedUntil)
/// } unlock: { method in
///     try await security.unlock(with: method, code: code)
/// }
/// ```
///
/// While an unlock runs, the button takes no taps and a second unlock waits. An unlock the app refuses counts as a
/// failed attempt, which the proxy gives the pad and note; an unlock the app accepts leaves it to the app to take the
/// lock away.
///
/// VoiceOver reads the template as a modal container, so it never reaches the app behind it: the brand, the button by
/// the app's words, the pad and the note. The template writes to the log under "ui.lock-template": at notice when it
/// appears, as it locks, and when it goes; at info each tap to unlock and each unlock, with the method; at warning each
/// failed attempt, with how many there have been while it showed; and at error an unlock that failed, with the method
/// and the error's type and case. Never a passcode, a digit of one, or the app's words.
///
/// Don't use it to hide one part of a screen, such as a private chat's messages: that's `concealed(_:label:)`.
///
/// - Made of: the template frame on the theme's opaque background, the templates' centred column, and a button in
///   ``PrimaryButtonStyle``.
/// - Used by: an app's lock as it opens or comes back, and its locked sections.
public struct LockTemplate<Pad: View, Brand: View, Biometrics: View, Note: View>: View {
    private let pad: (LockProxy) -> Pad
    private let brand: Brand
    private let biometrics: Biometrics
    private let note: (LockProxy) -> Note
    private let unlock: @MainActor (UnlockMethod) async throws -> Bool

    /// The unlock that's running.
    @State private var unlocking: UnlockMethod?
    /// How many unlocks the app refused while the lock showed.
    @State private var failedAttempts = 0
    /// Whether the lock asked for biometrics as it showed, which it does once.
    @State private var askedForBiometrics = false

    /// Creates a lock.
    ///
    /// - Parameters:
    ///   - pad: The app's passcode pad, built with the proxy, which unlocks with the passcode.
    ///   - brand: What the app is, above the rest; none by default.
    ///   - biometrics: The unlock button's label, in the app's words, such as "Unlock with Face ID"; none by default,
    ///     for no button and no biometrics.
    ///   - note: Under the pad, built with the proxy, such as the attempts left; none by default.
    ///   - unlock: The app's check of the method people chose: whether it unlocked.
    public init(
        @ViewBuilder pad: @escaping (LockProxy) -> Pad,
        @ViewBuilder brand: () -> Brand = { EmptyView() },
        @ViewBuilder biometrics: () -> Biometrics = { EmptyView() },
        @ViewBuilder note: @escaping (LockProxy) -> Note = { _ in EmptyView() },
        unlock: @escaping @MainActor (UnlockMethod) async throws -> Bool
    ) {
        self.pad = pad
        self.brand = brand()
        self.biometrics = biometrics()
        self.note = note
        self.unlock = unlock
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The lock.
    public var body: some View {
        let events = LockTemplateEvents(log: log)
        let proxy = LockProxy(isUnlocking: unlocking != nil, failedAttempts: failedAttempts) { method in
            start(method, isTapped: true)
        }
        TemplateFrame(
            LockTemplateEvents.self,
            phase: .loaded,
            refresh: nil,
            hasSideColumn: false
        ) { arrangement in
            TemplateCentredColumn(inset: arrangement.readableInset(in: arrangement.width)) {
                VStack(spacing: theme.spacing.xLarge) {
                    brand
                    if Biometrics.self != EmptyView.self {
                        Button {
                            start(.biometrics, isTapped: true)
                        } label: {
                            biometrics
                        }
                        .buttonStyle(.primary)
                        .disabled(unlocking != nil)
                    }
                    pad(proxy)
                    note(proxy)
                }
                .padding(.vertical, theme.spacing.xLarge)
            }
        } placeholder: { _ in
            EmptyView()
        } empty: {
            EmptyView()
        } failure: {
            EmptyView()
        } top: { _ in
            EmptyView()
        } bottom: {
            EmptyView()
        }
        .background {
            // The palette's background under the theme's surface, so a theme whose background lets things through
            // still hides the app.
            theme.palette.background
                .ignoresSafeArea()
        }
        .viewAccessibility(LockTemplateLook.cover)
        .task {
            guard Biometrics.self != EmptyView.self, !askedForBiometrics else { return }
            askedForBiometrics = true
            start(.biometrics, isTapped: false)
        }
        .task(id: unlocking) {
            guard let method = unlocking else { return }
            let ending = await LockTemplateLook.run(method, events: events, unlock: unlock)
            failedAttempts = LockTemplateLook.failures(after: ending, from: failedAttempts, events: events)
            unlocking = nil
        }
    }

    /// Starts an unlock with `method`, by a tap or not, unless one is running.
    private func start(_ method: UnlockMethod, isTapped: Bool) {
        let events = LockTemplateEvents(log: log)
        if LockTemplateLook.start(method, isTapped: isTapped, isUnlocking: unlocking != nil, events: events) {
            unlocking = method
        }
    }
}

/// What a lock's pad and note act with: whether an unlock is running, how many failed while the lock showed, and
/// unlocking.
///
/// The template gives the pad and the note one as it draws them.
@MainActor
public struct LockProxy {
    private let start: @MainActor (UnlockMethod) -> Void

    /// Whether the app's unlock is running: a pad takes no more digits until it ends.
    public let isUnlocking: Bool

    /// How many unlocks the app refused while the lock showed, such as a pad's rejections.
    public let failedAttempts: Int

    /// A proxy while an unlock runs or not, after `failedAttempts`, starting an unlock with `start`.
    init(isUnlocking: Bool, failedAttempts: Int, start: @escaping @MainActor (UnlockMethod) -> Void) {
        self.isUnlocking = isUnlocking
        self.failedAttempts = failedAttempts
        self.start = start
    }

    /// Runs the app's unlock with `method`, such as the passcode once people typed it all, and writes that people asked
    /// for it; while an unlock runs, does nothing.
    public func unlock(with method: UnlockMethod) {
        start(method)
    }
}

/// A lock's rules: how an unlock starts and ends, the failed attempts it counts, and what VoiceOver hears of it. Pure
/// value code, but for the events it's handed.
enum LockTemplateLook {
    /// How the app's unlock ended.
    enum Ending: Hashable, Sendable {
        /// The app unlocked.
        case unlocked
        /// The app refused it, such as for a wrong passcode or a face it didn't know: a failed attempt.
        case refused
        /// It failed, such as where biometrics weren't available.
        case failed
        /// It was cancelled, by people at the system's prompt or as the lock went.
        case cancelled
    }

    /// The lock: a modal container, so VoiceOver reads its parts and never the app behind it.
    static let cover = ViewAccessibility(element: .container, traits: .isModal)

    /// Whether an unlock with `method` starts, writing to `events` a tap that starts one: none starts while one runs.
    static func start(_ method: UnlockMethod, isTapped: Bool, isUnlocking: Bool, events: LockTemplateEvents) -> Bool {
        guard !isUnlocking else { return false }
        if isTapped {
            events.unlockTapped(method)
        }
        return true
    }

    /// Runs the app's `unlock` with `method` and writes how it ended to `events`: an unlock with its method, a failure
    /// with the error's type and case. A refusal writes nothing here, since it's counted as a failed attempt, and a
    /// cancelled one writes nothing.
    @MainActor
    static func run(
        _ method: UnlockMethod,
        events: LockTemplateEvents,
        unlock: @MainActor (UnlockMethod) async throws -> Bool
    ) async -> Ending {
        do {
            guard try await unlock(method) else { return .refused }
            events.unlocked(method)
            return .unlocked
        } catch is CancellationError {
            return .cancelled
        } catch {
            events.unlockFailed(method, error)
            return .failed
        }
    }

    /// The failed attempts after an unlock ended in `ending`, from `count`: one more for a refusal, written to `events`
    /// with the new count.
    static func failures(after ending: Ending, from count: Int, events: LockTemplateEvents) -> Int {
        guard ending == .refused else { return count }
        events.failedAttempt(count: count + 1)
        return count + 1
    }
}

/// What a lock writes to the log, under "ui.lock-template", besides what every template writes: locking, each tap to
/// unlock and each unlock with the method, each failed attempt with how many, and each failure with its error. Never a
/// passcode or the app's words.
struct LockTemplateEvents: TemplateEvents {
    /// The category a lock writes under.
    static let category = "ui.lock-template"

    let log: Log

    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The lock appeared, which is when the app locks: what every template writes as it appears, then that it
    /// locked, in that order. A lock only ever shows its content loaded.
    func appeared(_ phase: ContentPhase.Kind) {
        log.notice("appeared phase=\(name: phase)")
        locked()
    }

    /// The lock showed: the app is locked.
    func locked() {
        log.notice("locked")
    }

    /// People tapped to unlock with `method`, or gave the passcode.
    func unlockTapped(_ method: UnlockMethod) {
        log.info("unlockTapped method=\(name: method)")
    }

    /// The app unlocked with `method`.
    func unlocked(_ method: UnlockMethod) {
        log.info("unlocked method=\(name: method)")
    }

    /// The app refused an unlock: the `count`th while the lock showed.
    func failedAttempt(count: Int) {
        log.warning("failedAttempt count=\(count)")
    }

    /// An unlock with `method` failed with `error`.
    func unlockFailed(_ method: UnlockMethod, _ error: any Error) {
        log.error("unlockFailed method=\(name: method) error=\(error)")
    }
}
