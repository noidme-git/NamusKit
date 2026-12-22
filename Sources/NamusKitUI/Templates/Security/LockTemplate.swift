import NamusKitCore
import SwiftUI

/// The screen that covers an app while it's locked, until people unlock it with the device's biometrics or the app's
/// passcode.
///
/// It covers the whole app with the theme's opaque background, so nothing of the app shows through it, and it takes
/// every touch. In the middle of the screen, at the readable width, it draws the app's brand, a button that unlocks
/// with biometrics where the app offers them, the app's passcode pad, and a note under it. Biometrics come first: the
/// button asks for them by itself each time people come back to the app, as it becomes active, and again at a tap; the
/// pad is the fallback. Each part is a slot the app fills or leaves out:
///
/// - `pad`: the app's passcode pad, such as a ``NumberPad``, given a ``LockProxy`` to unlock with once people have
///   typed the passcode, and with the failed attempts to show.
/// - `brand`: what the app is, above the rest, such as its icon and name.
/// - `biometrics`: the unlock button's label, naming the method in the app's words, such as "Unlock with Face ID" with
///   its symbol. Leave it out, or fill it with an `if` that's false, where the device or the app offers no biometrics,
///   such as where people turned them off: the template then draws no button and never asks for them.
/// - `note`: under the pad, given the proxy: how many attempts are left, or how long until people can try again, such
///   as a ``CountdownText``.
/// - `unlock`: the app's check of the method people chose: it asks the system for biometrics, or checks the passcode
///   people typed, and returns whether it unlocked. Throw a `CancellationError` where the system's prompt was
///   cancelled, by people or by the system itself, which isn't a failed attempt.
///
/// ```swift
/// LockTemplate { lock in
///     NumberPad(code: $code, length: 6, rejections: lock.failedAttempts)
///         .disabled(lock.isUnlocking)
///         .onChange(of: code) { if code.count == 6 { lock.unlock(with: .passcode) } }
/// } brand: {
///     AppMark()
/// } biometrics: {
///     if settings.unlocksWithFaceID {
///         Label("Unlock with Face ID", systemImage: "faceid")
///     }
/// } note: { _ in
///     LockoutNote(until: security.lockedUntil)
/// } unlock: { method in
///     try await security.unlock(with: method, code: code)
/// }
/// ```
///
/// The button asks by itself only once the app is active, as the system cancels a prompt that comes sooner, such as
/// while the app is still coming to the front, and once each time people come back from another app or the Home
/// Screen: the system's prompt makes the app inactive and active again as it closes, and that isn't coming back, so a
/// prompt people cancelled isn't asked again until they tap. One unlock runs at a time: while it runs, the button takes
/// no taps and a second unlock is ignored, so a pad waits on ``LockProxy/isUnlocking`` before it takes digits. A
/// passcode the app refuses counts as a failed attempt, which the proxy gives the pad and note; biometrics the app
/// refuses aren't the passcode's attempts, so they're only written. An unlock the app accepts leaves it to the app to
/// take the lock away.
///
/// VoiceOver reads the template as a modal container, so it never reaches the app behind it: the brand, the button by
/// the app's words, the pad and the note. The template writes to the log under "ui.lock-template": at notice when it
/// appears, as it locks, and when it goes; at info each tap to unlock and each unlock, with the method; at warning each
/// unlock the app refused, with the method and how many with it the app has refused while the lock showed; and at
/// error an unlock that failed, with the method and the error's type and case. Never a passcode, a digit of one, or the
/// app's words.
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
    /// The unlocks the app refused while the lock showed, by method.
    @State private var refusals = LockTemplateLook.Refusals()

    /// Creates a lock.
    ///
    /// - Parameters:
    ///   - pad: The app's passcode pad, built with the proxy, which unlocks with the passcode.
    ///   - brand: What the app is, above the rest; none by default.
    ///   - biometrics: The unlock button's label, in the app's words, such as "Unlock with Face ID"; none by default,
    ///     or nothing, as from an `if` that's false, for no button and no biometrics.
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
        let proxy = LockProxy(isUnlocking: unlocking != nil, failedAttempts: refusals.failedAttempts) { method in
            start(method, isTapped: true)
        }
        TemplateScreen(LockTemplateEvents.self) { arrangement in
            TemplateCentredColumn(inset: arrangement.readableInset(in: arrangement.width)) {
                VStack(spacing: theme.spacing.xLarge) {
                    brand
                    // Drawn by what the app's label holds, not its type: a label behind an `if` that's false draws no
                    // button, and so asks for nothing.
                    TemplateSlot(biometrics) { label in
                        LockBiometricsButton(isUnlocking: unlocking != nil) { isTapped in
                            start(.biometrics, isTapped: isTapped)
                        } label: {
                            label
                        }
                    }
                    pad(proxy)
                    note(proxy)
                }
                .padding(.vertical, theme.spacing.xLarge)
            }
        }
        .background {
            // The palette's background under the theme's surface, so a theme whose background lets things through
            // still hides the app.
            theme.palette.background
                .ignoresSafeArea()
        }
        .viewAccessibility(LockTemplateLook.cover)
        .task(id: unlocking) {
            guard let method = unlocking else { return }
            let ending = await LockTemplateLook.run(method, events: events, unlock: unlock)
            refusals = refusals.after(ending, of: method, events: events)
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

/// The lock's button that unlocks with biometrics, in ``PrimaryButtonStyle``, labelled in the app's words, which also
/// asks for them by itself, as ``LockTemplateLook/AutomaticAsk`` says: the one owner of asking, so a lock that draws no
/// button never asks.
private struct LockBiometricsButton<Words: View>: View {
    private let isUnlocking: Bool
    private let start: @MainActor (_ isTapped: Bool) -> Void
    private let label: Words

    /// The button, taking no taps and asking for nothing by itself while `isUnlocking`, starting an unlock with
    /// biometrics through `start`, by a tap or not, labelled `label`, in the app's words.
    init(
        isUnlocking: Bool,
        start: @escaping @MainActor (_ isTapped: Bool) -> Void,
        @ViewBuilder label: () -> Words
    ) {
        self.isUnlocking = isUnlocking
        self.start = start
        self.label = label()
    }

    @Environment(\.scenePhase) private var scenePhase
    /// When the button last asked by itself.
    @State private var automaticAsk = LockTemplateLook.AutomaticAsk()

    var body: some View {
        Button {
            start(true)
        } label: {
            label
        }
        .buttonStyle(.primary)
        .disabled(isUnlocking)
        .onChange(of: scenePhase, initial: true) { _, phase in
            if automaticAsk.asks(at: phase, isUnlocking: isUnlocking) {
                start(false)
            }
        }
    }
}

/// What a lock's pad and note act with: whether an unlock is running, how many passcodes the app refused while the lock
/// showed, and unlocking.
///
/// The template gives the pad and the note one as it draws them.
@MainActor
public struct LockProxy {
    private let start: @MainActor (UnlockMethod) -> Void

    /// Whether the app's unlock is running: a pad takes no more digits until it ends.
    public let isUnlocking: Bool

    /// How many passcodes the app refused while the lock showed: what a pad shows as its rejections, and a note as the
    /// attempts used. Biometrics the app refused aren't counted here.
    public let failedAttempts: Int

    /// A proxy while an unlock runs or not, after `failedAttempts`, starting an unlock with `start`.
    init(isUnlocking: Bool, failedAttempts: Int, start: @escaping @MainActor (UnlockMethod) -> Void) {
        self.isUnlocking = isUnlocking
        self.failedAttempts = failedAttempts
        self.start = start
    }

    /// Runs the app's unlock with `method`, such as the passcode once people typed it all, and writes that people asked
    /// for it. While an unlock runs, it's ignored, so a pad waits on ``isUnlocking`` before it takes digits.
    public func unlock(with method: UnlockMethod) {
        start(method)
    }
}

/// A lock's rules: when it asks for biometrics by itself, how an unlock starts and ends, the refusals it counts, and
/// what VoiceOver hears of it. Pure value code, but for the events it's handed.
enum LockTemplateLook {
    /// When a lock asks for biometrics by itself: once each time people come back to the app, as it becomes active,
    /// and never while an unlock runs.
    ///
    /// It forgets that it asked only as the app goes to the background. The system's prompt makes the app inactive
    /// and then active again as it closes, so forgetting sooner would ask again the moment a prompt closed, in a loop
    /// people could leave only by leaving the app.
    struct AutomaticAsk: Hashable, Sendable {
        /// Whether the lock asked since people last came back to the app.
        private(set) var hasAsked = false

        /// The app's scene moved to `phase`, or the lock showed in it, while an unlock runs or not: whether the lock
        /// asks now. Only while the app is active, and once until it goes to the background.
        mutating func asks(at phase: ScenePhase, isUnlocking: Bool) -> Bool {
            switch phase {
            case .active:
                guard !hasAsked, !isUnlocking else { return false }
                hasAsked = true
                return true
            case .background:
                hasAsked = false
                return false
            default:
                return false
            }
        }
    }

    /// The unlocks the app refused while a lock showed, by method: the passcodes refused are the failed attempts the
    /// pad and note show; biometrics refused are counted apart, for the log alone.
    struct Refusals: Hashable, Sendable {
        private var counts: [UnlockMethod: Int] = [:]

        /// How many unlocks with `method` the app refused.
        subscript(method: UnlockMethod) -> Int {
            counts[method, default: 0]
        }

        /// The failed attempts the proxy gives the pad and note: the passcodes the app refused.
        var failedAttempts: Int {
            self[.passcode]
        }

        /// These refusals after an unlock with `method` ended in `ending`: one more of the method's for a refusal,
        /// written to `events` with the method and its new count; as they were for any other ending.
        func after(_ ending: Ending, of method: UnlockMethod, events: LockTemplateEvents) -> Self {
            guard ending == .refused else { return self }
            var refusals = self
            refusals.counts[method, default: 0] += 1
            events.failedAttempt(method, count: refusals[method])
            return refusals
        }
    }

    /// How the app's unlock ended.
    enum Ending: Hashable, Sendable {
        /// The app unlocked.
        case unlocked
        /// The app refused it, such as a wrong passcode, or a face it didn't know: counted by its method.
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
    /// with the error's type and case. A refusal writes nothing here, since ``Refusals`` counts and writes it, and a
    /// cancelled one writes nothing, however the app reports it (``AwaitedWork/wasCancelled(_:)``).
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
        } catch {
            guard !AwaitedWork.wasCancelled(error) else { return .cancelled }
            events.unlockFailed(method, error)
            return .failed
        }
    }
}

/// What a lock writes to the log, under "ui.lock-template", besides what every template writes: locking, each tap to
/// unlock and each unlock with the method, each refusal with the method and how many, and each failure with its error.
/// Never a passcode or the app's words.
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

    /// The app refused an unlock with `method`: the `count`th with it while the lock showed.
    func failedAttempt(_ method: UnlockMethod, count: Int) {
        log.warning("failedAttempt method=\(name: method) count=\(count)")
    }

    /// An unlock with `method` failed with `error`.
    func unlockFailed(_ method: UnlockMethod, _ error: any Error) {
        log.error("unlockFailed method=\(name: method) error=\(error)")
    }
}
