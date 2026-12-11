import NamusKitCore
import SwiftUI

/// A passcode pad: dots for the digits entered, and round keys for 0 to 9, delete, and where the app offers it, Face
/// ID, Touch ID or Optic ID.
///
/// Each key adds its digit to `code`, up to `length`, written in the locale's digits with a phone keypad's letters
/// under it; the dots above fill as digits are entered, so a glance tells how many. The app checks the code once it's
/// complete. Where it refuses one, it sets `isRejected`: the dots shake, or fade where motion is reduced, VoiceOver
/// announces "Passcode not accepted", and the theme's warning haptic plays; the app then clears the code. Where the app
/// locks the pad after too many tries, until `lockedUntil`, the keys wait, the pad says "Too many attempts" and counts
/// down to the end, and VoiceOver announces it; the keys come back at that time, as the app gives it. Keys are a fixed
/// size, so three fit across a narrow phone, and at the largest text sizes a long press shows a key large. The keys'
/// size, the spacing, the letters and how far the dots shake come from ``NumberPadTokens``. Each key plays the theme's
/// selection haptic.
///
/// ```swift
/// NumberPad(
///     code: $passcode,
///     isRejected: lock.didRefuse,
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
/// It writes to the log under "ui.number-pad": at debug how many digits are entered, as it changes; at info a delete,
/// a tap on the biometrics key, and the code completed; at warning a code the app refused. Never the digits.
///
/// Don't use it for a one-time code that arrives by message: that's a ``CodeField``, which the keyboard can fill.
/// Don't check the code inside it: the app checks it and sets `isRejected`.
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
    private let isRejected: Bool
    private let lockedUntil: Date?
    private let biometry: Biometry
    private let onBiometrics: (() -> Void)?

    /// Creates a passcode pad.
    ///
    /// - Parameters:
    ///   - code: The digits entered so far, as 0 to 9.
    ///   - length: How many digits the passcode has; at least one. Six by default.
    ///   - isRejected: Whether the app refused the code; false by default.
    ///   - lockedUntil: When a lockout after too many tries ends; nil, the default, for none.
    ///   - biometry: The biometrics the device offers, which name the biometrics key; Face ID by default.
    ///   - onBiometrics: What the biometrics key does; nil, the default, for no such key.
    public init(
        code: Binding<String>,
        length: Int = 6,
        isRejected: Bool = false,
        lockedUntil: Date? = nil,
        biometry: Biometry = .faceID,
        onBiometrics: (() -> Void)? = nil
    ) {
        self.code = code
        self.length = max(length, 1)
        self.isRejected = isRejected
        self.lockedUntil = lockedUntil
        self.biometry = biometry
        self.onBiometrics = onBiometrics
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @State private var rejections = 0
    @State private var presses = 0

    /// The pad.
    public var body: some View {
        let tokens = theme.components.numberPad
        let spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.large)
        TimelineView(.explicit(lockedUntil.map { [$0] } ?? [])) { context in
            let isLocked = NumberPadLook.isLocked(until: lockedUntil, at: context.date)
            VStack(spacing: spacing) {
                NumberPadDots(count: code.wrappedValue.count, length: length, rejections: rejections)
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
        }
        .haptic(.selection, trigger: presses)
        .haptic(.warning, trigger: rejections)
        .onChange(of: code.wrappedValue.count) { previous, count in
            NumberPadLook.countChanged(from: previous, to: count, length: length, events: NumberPadEvents(log: log))
        }
        .onChange(of: isRejected) { _, isRejected in
            guard isRejected else { return }
            rejections += 1
            NumberPadLook.rejected(events: NumberPadEvents(log: log), locale: locale, announcer: announcer)
        }
        .onChange(of: lockedUntil) { _, lockedUntil in
            guard lockedUntil != nil else { return }
            announcer.announce(SpokenTitle.resource(NumberPadLook.tooManyAttemptsWords).resolved(in: locale))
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
    let rejections: Int

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let distance = TokenSafety.spacing(
            theme.components.numberPad.shakeDistance,
            in: theme,
            standard: theme.spacing.small
        )
        let isReduced = theme.motion == .reduced
        HStack(spacing: theme.spacing.medium) {
            ForEach(0..<length, id: \.self) { index in
                IndicatorDot(isActive: index < count, size: .large)
            }
        }
        // A code reads from left to right in every language, as digits do.
        .environment(\.layoutDirection, .leftToRight)
        .keyframeAnimator(initialValue: NumberPadShake(), trigger: rejections) { dots, shake in
            dots
                .offset(x: shake.offset)
                .opacity(shake.opacity)
        } keyframes: { _ in
            KeyframeTrack(\.offset) {
                for offset in NumberPadLook.shakeOffsets(distance: isReduced ? 0 : distance) {
                    LinearKeyframe(offset, duration: NumberPadLook.shakeStep)
                }
            }
            KeyframeTrack(\.opacity) {
                for opacity in NumberPadLook.fadeOpacities(isReduced: isReduced, floor: theme.opacities.disabled) {
                    LinearKeyframe(opacity, duration: NumberPadLook.fadeStep)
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

/// The lines a locked pad shows: that there were too many attempts, and the time left until the keys come back.
private struct NumberPadLockout: View {
    let end: Date

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: theme.spacing.xxSmall) {
            Text(NumberPadLook.tooManyAttemptsWords)
                .textRole(.footnote)
                .foregroundStyle(theme.palette.warning.text)
                .multilineTextAlignment(.center)
            HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xxSmall) {
                Text(NumberPadLook.tryAgainInWords)
                    .textRole(.footnote)
                    .viewAccessibility(.hidden)
                CountdownText(until: end, endedText: Text(NumberPadLook.tryAgainNowWords), warningBelow: .zero)
                    .viewAccessibility(NumberPadLook.lockoutAccessibility)
            }
        }
        .textMarkRoom(.vertical)
    }
}

/// What a number pad's keys do, what it says, and what VoiceOver hears of it.
enum NumberPadLook {
    /// The digits of the first three rows of keys, as a phone's keypad lays them out.
    static let digitRows = [[1, 2, 3], [4, 5, 6], [7, 8, 9]]
    /// The symbol of the delete key.
    static let deleteSymbol = "delete.backward"
    /// The largest text size a key's digit draws at: the keys keep their size so three fit across a phone, and a long
    /// press shows a key large past it.
    static let largestKeyTextSize = DynamicTypeSize.xxxLarge
    /// How long each step of the shake lasts, in seconds.
    static let shakeStep: TimeInterval = 0.06
    /// How long each step of the fade lasts where motion is reduced, in seconds.
    static let fadeStep: TimeInterval = 0.15

    /// The letters a phone's keypad gives `digit`, "ABC" for 2; nil for 0 and 1, which have none.
    static func letters(_ digit: Int) -> String? {
        switch digit {
        case 2: "ABC"
        case 3: "DEF"
        case 4: "GHI"
        case 5: "JKL"
        case 6: "MNO"
        case 7: "PQRS"
        case 8: "TUV"
        case 9: "WXYZ"
        default: nil
        }
    }

    /// The offsets the dots move through as they shake, `distance` points each way, settling back; all zero where
    /// motion is reduced and the distance is zero.
    static func shakeOffsets(distance: CGFloat) -> [CGFloat] {
        [distance, -distance, distance * 0.6, -distance * 0.6, distance * 0.3, 0]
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
