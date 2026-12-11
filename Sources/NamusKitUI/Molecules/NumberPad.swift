import NamusKitCore
import SwiftUI

/// A passcode pad: dots for the digits entered, and round keys for 0 to 9, delete, and where the app offers it, Face
/// ID, Touch ID or Optic ID.
///
/// Each key adds its digit to `code`, up to `length`, written in the locale's digits with a phone keypad's letters
/// under it; the dots above fill as digits are entered, so a glance tells how many. The app checks the code once it's
/// complete. Each time it refuses one, it counts the refusal in `rejections`: the dots shake at the theme's pace, or
/// fade where motion is reduced, VoiceOver announces "Passcode not accepted", and the theme's warning haptic plays,
/// for the second wrong code as for the first; the app then clears the code. Where the app locks the pad after too
/// many tries, until `lockedUntil`, the keys wait, the pad says "Too many attempts" and counts down to the end, and
/// VoiceOver announces it, as it locks or as a pad that's already locked appears; the keys come back at that time, as
/// the app gives it, the lockout's lines go, and VoiceOver announces "Try again now". The keys are as large as the
/// theme asks where there's room, and smaller where the space offered is narrower or shorter, so four rows of three
/// fit a narrow phone in every theme, never below ``HitArea/minimumSize``; their digits stop growing with the text at
/// a size that fits, and at the largest text sizes a long press shows a key large. The keys' size, the spacing, the
/// letters and how far the dots shake come from ``NumberPadTokens``. Each key plays the theme's selection haptic.
///
/// ```swift
/// NumberPad(
///     code: $passcode,
///     rejections: lock.refusals,
///     lockedUntil: lock.lockedUntil,
///     biometry: .faceID
/// ) {
///     lock.unlockWithBiometrics()
/// }
/// .onChange(of: passcode) { _, code in
///     if code.count == 6 { lock.check(code) }
/// }
/// ```
///
/// VoiceOver reads the dots as "Passcode", with how many digits are entered as their value, "2 of 6 digits entered",
/// never the digits; each key as a button named by its digit, and the others as "Delete digit" and "Use Face ID". Voice
/// Control answers to the same names, and each key takes the keyboard's focus ring.
///
/// It writes to the log under "ui.number-pad": at debug how many digits are entered, as it changes, and the keys
/// locking and coming back; at info a delete, a tap on the biometrics key, and the code completed; at warning a code
/// the app refused. Never the digits.
///
/// Don't use it for a one-time code that arrives by message: that's a ``CodeField``, which the keyboard can fill.
/// Don't check the code inside it: the app checks it and counts each refusal in `rejections`.
///
/// - Made of: buttons in ``SecondaryButtonStyle`` for the digits, ``IconButton``s for delete and biometrics,
///   ``IndicatorDot``s for the digits entered, and a ``CountdownText`` to the end of a lockout.
/// - Used by: an app's lock screen, passcode set-up and app lock settings.
public struct NumberPad: View {
    /// The biometrics the device offers, which name the key that unlocks with them.
    public enum Biometry: Sendable, Hashable, CaseIterable {
        /// Face ID.
        case faceID
        /// Touch ID.
        case touchID
        /// Optic ID.
        case opticID
    }

    private let code: Binding<String>
    private let length: Int
    private let rejections: Int
    private let lockedUntil: Date?
    private let biometry: Biometry
    private let onBiometrics: (() -> Void)?

    /// Creates a passcode pad.
    ///
    /// - Parameters:
    ///   - code: The digits entered so far, as 0 to 9.
    ///   - length: How many digits the passcode has; at least one. Six by default.
    ///   - rejections: How many codes the app has refused; 0 by default. Each rise is one refusal, shown and announced;
    ///     setting it lower, as back to 0 once the pad unlocks, shows nothing.
    ///   - lockedUntil: When a lockout after too many tries ends; nil, the default, for none.
    ///   - biometry: The biometrics the device offers, which name the biometrics key; Face ID by default.
    ///   - onBiometrics: What the biometrics key does; nil, the default, for no such key.
    public init(
        code: Binding<String>,
        length: Int = 6,
        rejections: Int = 0,
        lockedUntil: Date? = nil,
        biometry: Biometry = .faceID,
        onBiometrics: (() -> Void)? = nil
    ) {
        self.code = code
        self.length = max(length, 1)
        self.rejections = rejections
        self.lockedUntil = lockedUntil
        self.biometry = biometry
        self.onBiometrics = onBiometrics
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    /// How many refusals the dots and the haptic have shown: one more at each of the app's.
    @State private var refusalsShown = 0
    @State private var presses = 0

    /// The pad.
    public var body: some View {
        let tokens = theme.components.numberPad
        let spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.large)
        TimelineView(NumberPadLockSchedule(end: lockedUntil)) { context in
            let isLocked = NumberPadLook.isLocked(until: lockedUntil, at: context.date)
            VStack(spacing: spacing) {
                NumberPadDots(count: code.wrappedValue.count, length: length, refusals: refusalsShown)
                if isLocked, let lockedUntil {
                    NumberPadLockout(end: lockedUntil)
                }
                NumberPadKeys(
                    spacing: spacing,
                    canBiometrics: onBiometrics != nil,
                    biometry: biometry,
                    press: press
                )
                .disabled(isLocked)
            }
            // The timeline draws again at the lockout's end, so its running out is a change here, as the app's
            // locking and lifting it are.
            .onChange(of: isLocked, initial: true) { wasLocked, isLocked in
                NumberPadLook.lockChanged(
                    from: wasLocked,
                    to: isLocked,
                    events: NumberPadEvents(log: log),
                    locale: locale,
                    announcer: announcer
                )
            }
        }
        .haptic(.selection, trigger: presses)
        .haptic(.warning, trigger: refusalsShown)
        .onChange(of: code.wrappedValue.count) { previous, count in
            NumberPadLook.countChanged(from: previous, to: count, length: length, events: NumberPadEvents(log: log))
        }
        .onChange(of: rejections) { previous, current in
            guard NumberPadLook.isRefusal(from: previous, to: current) else { return }
            refusalsShown += 1
            NumberPadLook.rejected(events: NumberPadEvents(log: log), locale: locale, announcer: announcer)
        }
    }

    /// Does what the key for `key` asks.
    private func press(_ key: NumberPadKey) {
        presses += 1
        NumberPadLook.press(
            key,
            code: code,
            length: length,
            events: NumberPadEvents(log: log),
            onBiometrics: onBiometrics
        )
    }
}

/// A key of a number pad.
enum NumberPadKey: Hashable, Sendable {
    /// A digit, 0 to 9.
    case digit(Int)
    /// Delete the last digit.
    case delete
    /// Unlock with biometrics.
    case biometrics
}

/// A number pad's dots: one for each digit of the code, filled for each entered, shaking at a refused code.
private struct NumberPadDots: View {
    let count: Int
    let length: Int
    let refusals: Int

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let distance = TokenSafety.spacing(
            theme.components.numberPad.shakeDistance,
            in: theme,
            standard: theme.spacing.small
        )
        let motion = theme.motion
        let isReduced = motion == .reduced
        let offsets = NumberPadLook.shakeOffsets(distance: isReduced ? 0 : distance)
        HStack(spacing: theme.spacing.medium) {
            ForEach(0..<length, id: \.self) { index in
                IndicatorDot(isActive: index < count, size: .large)
            }
        }
        // A code reads from left to right in every language, as digits do.
        .environment(\.layoutDirection, .leftToRight)
        .keyframeAnimator(initialValue: NumberPadShake(), trigger: refusals) { dots, shake in
            dots
                .offset(x: shake.offset)
                .opacity(shake.opacity)
        } keyframes: { _ in
            KeyframeTrack(\.offset) {
                for offset in offsets {
                    LinearKeyframe(offset, duration: NumberPadLook.shakeStep(motion))
                }
            }
            KeyframeTrack(\.opacity) {
                for opacity in NumberPadLook.fadeOpacities(isReduced: isReduced, floor: theme.opacities.disabled) {
                    LinearKeyframe(opacity, duration: NumberPadLook.fadeStep(motion))
                }
            }
        }
        .viewAccessibility(NumberPadLook.dotsAccessibility(count: count, length: length))
    }
}

/// Where a number pad's dots are in their shake: how far to the side, and how faint.
struct NumberPadShake {
    /// How far to the side, in points.
    var offset: CGFloat = 0
    /// How opaque.
    var opacity: Double = 1
}

/// The lines a locked pad shows: that there were too many attempts, and the time left until the keys come back. They
/// go as the lockout ends, so the countdown never shows an end of its own; VoiceOver hears "Try again now" then.
private struct NumberPadLockout: View {
    let end: Date

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: theme.spacing.xxSmall) {
            Text(NumberPadLook.tooManyAttemptsWords)
                .textLook(NumberPadLook.tooManyAttemptsLook)
                .multilineTextAlignment(.center)
            HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xxSmall) {
                Text(NumberPadLook.tryAgainInWords)
                    .textRole(.footnote)
                    .viewAccessibility(.hidden)
                CountdownText(until: end, endedText: Text(verbatim: ""), warningBelow: .zero)
                    .viewAccessibility(NumberPadLook.lockoutAccessibility)
            }
        }
        .textMarkRoom(.vertical)
    }
}

/// When a number pad redraws for its lockout: as it appears, so a pad that's locked shows it at once, then at the
/// lockout's end, when the keys come back. An explicit schedule of the end alone would draw its first frame at the
/// end, as if the lockout were already over.
struct NumberPadLockSchedule: TimelineSchedule {
    /// When the lockout ends; nil for none.
    let end: Date?

    /// `startDate`, then the lockout's end while it's still to come.
    func entries(from startDate: Date, mode: TimelineScheduleMode) -> [Date] {
        guard let end, end > startDate else { return [startDate] }
        return [startDate, end]
    }
}

/// What a number pad's keys do, what it says, and what VoiceOver hears of it.
enum NumberPadLook {
    /// The digits of the first three rows of keys, in the order a phone's keypad lays them out, three to a row.
    static let rowDigits = Array(1...9)
    /// The symbol of the delete key.
    static let deleteSymbol = "delete.backward"
    /// How "Too many attempts" looks: a footnote in the warning's text colour.
    static let tooManyAttemptsLook = TextLook(.footnote, coloring: .tone(.warning))
    /// The largest text size a key's digit draws at: the keys don't grow with the text, so a row of three fits a
    /// phone, and a long press shows a key large past it.
    static let largestKeyTextSize = DynamicTypeSize.xxxLarge
    /// The swings of a shake, as shares of its distance: a head shaken no, each swing smaller, settling back. The
    /// tokens give the distance and the theme's motion the pace.
    static let shakeShape: [CGFloat] = [1, -1, 0.6, -0.6, 0.3, 0]

    /// How long each step of the shake lasts in `motion`, in seconds: the whole shake takes the theme's standard
    /// motion, so a calm theme shakes sooner done and a lively one longer.
    static func shakeStep(_ motion: Theme.MotionStyle) -> TimeInterval {
        motion.duration(.standard) / Double(shakeShape.count)
    }

    /// How long each step of the fade lasts where motion is reduced, in seconds: the theme's standard motion each way.
    static func fadeStep(_ motion: Theme.MotionStyle) -> TimeInterval {
        motion.duration(.standard)
    }

    /// The offsets the dots move through as they shake, `distance` points each way, settling back; all zero where
    /// motion is reduced and the distance is zero.
    static func shakeOffsets(distance: CGFloat) -> [CGFloat] {
        shakeShape.map { $0 * distance }
    }

    /// The opacities the dots fade through at a refused code: down to `floor` and back where motion is reduced, so
    /// the refusal still shows; else they stay opaque, as the shake shows it.
    static func fadeOpacities(isReduced: Bool, floor: Double) -> [Double] {
        isReduced ? [floor, 1] : [1]
    }

    /// Whether the keys wait at `date`, while a lockout that ends at `end` runs.
    static func isLocked(until end: Date?, at date: Date) -> Bool {
        end.map { date < $0 } ?? false
    }

    /// Does what `key` asks: a digit is added to `code` while it's shorter than `length`, and the last digit removed
    /// for delete, each kept as 0 to 9; biometrics runs the app's `onBiometrics`. Each person's press is written to
    /// `events`, never a digit.
    static func press(
        _ key: NumberPadKey,
        code: Binding<String>,
        length: Int,
        events: NumberPadEvents,
        onBiometrics: (() -> Void)?
    ) {
        switch key {
        case .digit(let digit):
            guard code.wrappedValue.count < length, (0...9).contains(digit) else { return }
            code.wrappedValue.append(String(digit))
        case .delete:
            events.deleteTapped()
            guard !code.wrappedValue.isEmpty else { return }
            code.wrappedValue.removeLast()
        case .biometrics:
            events.biometricsTapped()
            onBiometrics?()
        }
    }

    /// How many digits are entered went from `previous` to `count`, of `length`: written, and the code completed as it
    /// reaches the length.
    static func countChanged(from previous: Int, to count: Int, length: Int, events: NumberPadEvents) {
        events.entered(count: count)
        if count >= length, previous < length {
            events.completed()
        }
    }

    /// Whether the app's count of refusals going from `previous` to `current` is a refusal: it rose. A count set lower,
    /// as back to 0, is none.
    static func isRefusal(from previous: Int, to current: Int) -> Bool {
        current > previous
    }

    /// The keys went from waiting, `wasLocked`, to `isLocked`, or the pad appeared with them so, when the two are the
    /// same. As they lock, or as a locked pad appears, "Too many attempts" is announced; as they come back, at the
    /// lockout's end or as the app lifts it, "Try again now". Each change is written to `events` and announced in
    /// `locale` through `announcer`; a pad that appears unlocked says nothing.
    @MainActor
    static func lockChanged(
        from wasLocked: Bool,
        to isLocked: Bool,
        events: NumberPadEvents,
        locale: Locale,
        announcer: Announcer
    ) {
        guard isLocked || wasLocked else { return }
        events.lockChanged(isLocked: isLocked)
        let words = isLocked ? tooManyAttemptsWords : tryAgainNowWords
        announcer.announce(SpokenTitle.resource(words).resolved(in: locale))
    }

    /// The app refused the code: written to `events`, and announced in `locale` through `announcer`.
    @MainActor
    static func rejected(events: NumberPadEvents, locale: Locale, announcer: Announcer) {
        events.rejected()
        announcer.announce(SpokenTitle.resource(notAcceptedWords).resolved(in: locale))
    }

    /// What VoiceOver hears of the dots: "Passcode", with how many digits are entered of how many as its value.
    static func dotsAccessibility(count: Int, length: Int) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(.kit(passcodeWords)),
            value: .kit(enteredWords(min(max(count, 0), length), of: length))
        )
    }

    /// What VoiceOver hears of a digit's key: its digit, in the reader's locale, as the system reads a button; Voice
    /// Control answers to it, and a long press at the largest text sizes shows it large.
    static func keyAccessibility(_ digit: Int) -> ViewAccessibility {
        let name = ViewAccessibility.Words.formatted(digit, format: IntegerFormatStyle<Int>.number)
        return ViewAccessibility(label: .words(name), inputLabels: [name], showsLargeContentViewer: true)
    }

    /// What VoiceOver hears of the lockout's countdown: "Try again in", in place of the countdown's own "Time left",
    /// with its time left as the value.
    static var lockoutAccessibility: ViewAccessibility {
        ViewAccessibility(label: .words(.kit(tryAgainInWords)))
    }

    /// The symbol of the biometrics key for `biometry`.
    static func biometricsSymbol(_ biometry: NumberPad.Biometry) -> String {
        switch biometry {
        case .faceID: "faceid"
        case .touchID: "touchid"
        case .opticID: "opticid"
        }
    }
}

#Preview("Number pad") {
    ThemesPreview {
        NumberPad(code: .constant("12"), length: 6) {}
        NumberPad(code: .constant(""), lockedUntil: .now.addingTimeInterval(300))
    }
}
