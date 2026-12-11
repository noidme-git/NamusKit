import NamusKitCore
import SwiftUI

/// An allowance and what's left of it: "3 of 5 left", "12 of 30 left", "Unlimited", with when it renews.
///
/// The app's noun says what's counted, such as "Super Likes" or "Contacts you can view". Where the allowance has a
/// total, a bar shows the share left, with the count beside it; without one, the count alone; an unlimited allowance
/// says so, with no bar. Once none are left the bar and the words take the warning's tone, and the words say "None
/// left", so it shows by more than colour. Where the app gives a renewal date, a line under it counts down to it,
/// "Renews in 3:59:12", as a ``CountdownText`` does. The kit shows only the app's own numbers: it never counts down an
/// allowance by itself, never makes up a shortage, and shows a renewal only at the date the app gives. The bar's
/// tones come from ``QuotaMeterTokens``. The noun starts, and the count ends, the theme's smallest spacing in from the
/// meter's sides, grown with the text, as ``TextMarkRoom`` keeps: a Devanagari word's headline can reach past the
/// start of its line. The bar's gauge keeps that room itself; the meter keeps it around the words it draws on its own.
///
/// ```swift
/// QuotaMeter(.limited(remaining: 3, total: 5, renewalDate: likes.renewal), noun: Text("Super Likes"))
/// QuotaMeter(.limited(remaining: 12), noun: Text("Contacts you can view"))
/// QuotaMeter(.unlimited, noun: Text("Likes"))
/// ```
///
/// VoiceOver reads the allowance as one element, the noun with what's left as its value, "Super Likes, 3 of 5 left",
/// and the renewal after it as "Renews in" with the time left in words, "4 hours, 12 minutes". It isn't a control.
///
/// It writes to the log under "ui.quota-meter", at debug, which band of the allowance it shows as it appears and as
/// that changes, `some`, `none` or `unlimited`, and at warning when it shows none left. Never the noun, the counts or
/// the date.
///
/// Don't use it to hurry people into buying more: show the real numbers, and say what renews them.
///
/// - Made of: the noun in a text role, a `Gauge` with ``CapacityGaugeStyle`` whose value's label counts what's left,
///   and a ``CountdownText`` to the renewal. What's left is the kit's own phrase, "3 of 5 left", rather than a
///   ``CountText``: a part of a total is two numbers in one string of the kit's catalogue, which each language orders
///   as it reads them, and ``CountText`` writes one count with the app's noun.
/// - Used by: an app's likes and super likes, contact views, boosts and other allowances.
public struct QuotaMeter: View {
    private let quota: Quota
    private let noun: Text

    /// Creates a meter of an allowance named by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - quota: The allowance, as the app counts it.
    ///   - nounKey: What's counted, such as "Super Likes".
    public init(_ quota: Quota, noun nounKey: LocalizedStringKey) {
        self.init(quota, noun: Text(nounKey))
    }

    /// Creates a meter of an allowance named by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(_ quota: Quota, noun nounResource: LocalizedStringResource) {
        self.init(quota, noun: Text(nounResource))
    }

    /// Creates a meter of an allowance named by a string shown as it is.
    @_disfavoredOverload
    public init<Noun: StringProtocol>(_ quota: Quota, noun: Noun) {
        self.init(quota, noun: Text(noun))
    }

    /// Creates a meter of an allowance named by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - quota: The allowance, as the app counts it.
    ///   - noun: What's counted.
    public init(_ quota: Quota, noun: Text) {
        self.quota = quota
        self.noun = noun
    }

    @Environment(\.resolvedTheme) private var theme

    /// The meter.
    public var body: some View {
        let tokens = theme.components.quotaMeter
        let band = QuotaMeterBand(quota)
        let tone = QuotaMeterLook.tone(band, tokens: tokens)
        VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
            Group {
                if let fraction = quota.fractionRemaining {
                    Gauge(value: fraction) {
                        noun
                    } currentValueLabel: {
                        QuotaMeterLook.countText(quota, band: band, tone: tone)
                    }
                    .gaugeStyle(.capacity(tone: tone))
                } else {
                    let line = theme.sideBySideLayout(
                        alignment: .firstTextBaseline,
                        spacing: theme.spacing.small,
                        stackedSpacing: theme.spacing.xxSmall
                    )
                    line {
                        noun
                            .textLook(TextLook(.footnote, coloring: .primary))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        QuotaMeterLook.countText(quota, band: band, tone: tone)
                    }
                    .textMarkRoom(CapacityGaugeStyle.textMarkEdges)
                }
            }
            .viewAccessibility(QuotaMeterLook.accessibility(quota, noun: noun))
            if case .limited(_, _, let renewal?) = quota {
                QuotaMeterRenewal(date: renewal)
                    .textMarkRoom(.horizontal)
            }
        }
        .textMarkRoom(.bottom)
        .logsShowing(band, as: QuotaMeterEvents.self)
    }
}

/// The line under a meter that counts down to its renewal: "Renews in", then the time left.
private struct QuotaMeterRenewal: View {
    let date: Date

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xxSmall) {
            Text(QuotaMeterLook.renewsInWords)
                .textRole(.footnote)
                .viewAccessibility(.hidden)
            CountdownText(until: date, endedText: Text(QuotaMeterLook.renewingWords), warningBelow: .zero)
                .viewAccessibility(QuotaMeterLook.renewalAccessibility)
        }
    }
}

/// Which part of its range an allowance shows: what the log writes, never the counts.
enum QuotaMeterBand: Hashable, Sendable, CaseIterable {
    /// Some are left.
    case some
    /// None are left.
    case none
    /// As many as the person likes.
    case unlimited

    /// The band of `quota`.
    init(_ quota: Quota) {
        if case .unlimited = quota {
            self = .unlimited
        } else {
            self = quota.isExhausted ? .none : .some
        }
    }
}

/// What a quota meter says, in which tone, and what VoiceOver hears of it.
enum QuotaMeterLook {
    /// The tone of the bar, and of the words once none are left: the tokens' exhausted tone, warning unless they say,
    /// once none are left; else their tone, the accent unless they say.
    static func tone(_ band: QuotaMeterBand, tokens: QuotaMeterTokens) -> Tone {
        band == .none ? tokens.exhaustedTone ?? .warning : tokens.tone ?? .accent
    }

    /// What's left, in words: "3 of 5 left", "12 left", "None left" or "Unlimited".
    static func countWords(_ quota: Quota) -> LocalizedStringResource {
        switch quota {
        case .unlimited:
            return unlimitedWords
        case .limited(_, let total, _):
            guard let remaining = quota.shownRemaining, remaining > 0 else { return noneLeftWords }
            if let total, total > 0 {
                return leftWords(remaining, of: total)
            }
            return KitWords.left(remaining)
        }
    }

    /// How what's left looks in `band`: a footnote with digits of one width, in the secondary text colour; once none
    /// are left, in `tone`'s, as the bar is, so the words say it with the bar.
    static func countLook(_ band: QuotaMeterBand, tone: Tone) -> TextLook {
        TextLook(.footnote, usesMonospacedDigits: true, coloring: band == .none ? .tone(tone) : .secondary)
    }

    /// What's left of `quota` as the meter shows it, in its look for `band` and `tone`.
    @MainActor
    static func countText(_ quota: Quota, band: QuotaMeterBand, tone: Tone) -> some View {
        Text(countWords(quota))
            .textLook(countLook(band, tone: tone))
    }

    /// What VoiceOver hears of the allowance: one element, the app's noun, with what's left as its value.
    static func accessibility(_ quota: Quota, noun: Text) -> ViewAccessibility {
        ViewAccessibility(element: .ignoringParts, label: .words(.given(noun)), value: .kit(countWords(quota)))
    }

    /// What VoiceOver hears of the renewal: "Renews in", in place of the countdown's own "Time left", with its time
    /// left as the value.
    static var renewalAccessibility: ViewAccessibility {
        ViewAccessibility(label: .words(.kit(renewsInWords)))
    }

    /// "3 of 5 left": how many are left of an allowance that renews at a total.
    static func leftWords(_ count: Int, of total: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(max(count, 0)) of \(max(total, 0)) left",
            bundle: #bundle,
            comment: """
                How much of an allowance is left, such as 3 of 5 left: likes, contacts a person may view, or boosts, \
                which renew to the second number. Shown beside a bar and read by VoiceOver. Translators may put the \
                numbers in the order the language reads them. The one form is for a single one left.
                """
        )
    }

    /// "Unlimited".
    static var unlimitedWords: LocalizedStringResource {
        LocalizedStringResource(
            "Unlimited",
            bundle: #bundle,
            comment: """
                Beside an allowance such as likes or contacts a person may view, and read by VoiceOver: there's no \
                limit on it.
                """
        )
    }

    /// "None left".
    static var noneLeftWords: LocalizedStringResource {
        LocalizedStringResource(
            "None left",
            bundle: #bundle,
            comment: """
                Beside an allowance such as likes or contacts a person may view, and read by VoiceOver: all of it is \
                used until it renews.
                """
        )
    }

    /// "Renews in".
    static var renewsInWords: LocalizedStringResource {
        LocalizedStringResource(
            "Renews in",
            bundle: #bundle,
            comment: """
                Before a countdown under an allowance such as likes, and VoiceOver's name for that countdown: the time \
                left until the allowance renews, such as Renews in 3:59:12.
                """
        )
    }

    /// "Renewing": what the countdown shows once its time has run out, until the app gives the renewed allowance.
    static var renewingWords: LocalizedStringResource {
        LocalizedStringResource(
            "Renewing",
            bundle: #bundle,
            comment: """
                Shown in place of the countdown under an allowance such as likes once its time has run out, while the \
                app renews it.
                """
        )
    }
}

/// What a quota meter writes to the log, under "ui.quota-meter": the band it shows as it appears and changes, and a
/// warning when it shows none left. Never the noun, the counts or the date.
struct QuotaMeterEvents: ShowingEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.quota-meter"

    /// Events written to `log`, under the meter's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The meter appeared, showing `band`.
    func appeared(_ band: QuotaMeterBand) {
        shown(band)
    }

    /// The band the meter shows changed to `band`.
    func changed(_ band: QuotaMeterBand) {
        shown(band)
    }

    /// The meter went; nothing to write, since what it showed was written as it appeared.
    func disappeared() {}

    /// Writes `band`, and warns when it's none left.
    private func shown(_ band: QuotaMeterBand) {
        log.debug("shown band=\(name: band)")
        if band == .none {
            log.warning("exhaustedShown")
        }
    }
}

#Preview("Quota meter") {
    ThemesPreview {
        VStack(alignment: .leading, spacing: 16) {
            QuotaMeter(
                .limited(remaining: 3, total: 5, renewalDate: .now.addingTimeInterval(4 * 3_600)),
                noun: String("Super Likes")
            )
            QuotaMeter(.limited(remaining: 0, total: 30), noun: String("Contacts you can view"))
            QuotaMeter(.limited(remaining: 12), noun: String("Boosts"))
            QuotaMeter(.unlimited, noun: String("Likes"))
        }
        .frame(width: 260)
    }
}
