import NamusKitCore
import SwiftUI

/// How close something is to a threshold, in the app's sentence over a bar: "Add ₹149 more for free delivery", or
/// "3 more stamps for a free coffee".
///
/// The bar fills with the progress the app gives, from 0 to 1, in the tokens' tone; at 1 the threshold is reached, the
/// bar turns the reached tone and a checkmark comes before the sentence, so reaching it never shows by colour alone.
/// The sentence and its numbers are the app's: the kit never works out an amount.
///
/// ```swift
/// ThresholdNote("Add ₹149 more for free delivery", progress: cart.total / freeDeliveryFrom)
/// ThresholdNote(Text("You've got free delivery"), progress: 1)
/// ```
///
/// - States: below the threshold; reached, with a checkmark and the reached tone.
/// - Interactions: none.
///
/// VoiceOver reads it as one element: the app's sentence, then how far along it is as a whole percentage, rounded
/// down, so it says "100 percent" only once it's reached. When the threshold is reached while it shows, VoiceOver
/// announces the sentence, where it was given as a resource or a string, or the kit's "Reached" where it was a key or a
/// `Text`, whose words the kit can't read back. It writes to the log under "ui.threshold-note", at debug, each time the
/// threshold is reached and each time it's no longer: never the sentence, an amount or the progress.
///
/// Don't use it for progress people wait on, such as a download: that's a `ProgressView`. Don't make up an urgency the
/// app's numbers don't have.
///
/// - Made of: a `Gauge` in ``CapacityGaugeStyle``, labelled by the sentence with an ``Icon`` checkmark once reached,
///   in the tones of ``ThresholdNoteTokens``.
/// - Used by: ``PromotionList``, for an offer a cart doesn't reach yet; an app's cart and checkout; and loyalty cards.
public struct ThresholdNote: View {
    private let sentence: Text
    private let spoken: SpokenTitle?
    private let progress: Double

    /// Creates a threshold note with a sentence looked up in the app's strings.
    ///
    /// - Parameters:
    ///   - sentenceKey: The app's sentence, such as "Add ₹149 more for free delivery".
    ///   - progress: How far along it is, from 0 to 1; 1 or more is reached.
    public init(_ sentenceKey: LocalizedStringKey, progress: Double) {
        self.init(sentence: Text(sentenceKey), spoken: nil, progress: progress)
    }

    /// Creates a threshold note with a sentence from a localized string resource, such as one from a package's bundle.
    ///
    /// - Parameters:
    ///   - sentenceResource: The app's sentence.
    ///   - progress: How far along it is, from 0 to 1; 1 or more is reached.
    @_disfavoredOverload
    public init(_ sentenceResource: LocalizedStringResource, progress: Double) {
        self.init(sentence: Text(sentenceResource), spoken: .resource(sentenceResource), progress: progress)
    }

    /// Creates a threshold note with a sentence shown as it is.
    ///
    /// - Parameters:
    ///   - sentence: The app's sentence.
    ///   - progress: How far along it is, from 0 to 1; 1 or more is reached.
    @_disfavoredOverload
    public init<Sentence: StringProtocol>(_ sentence: Sentence, progress: Double) {
        self.init(sentence: Text(sentence), spoken: .plain(String(sentence)), progress: progress)
    }

    /// Creates a threshold note with a sentence in a `Text`, such as one with a formatted amount.
    ///
    /// - Parameters:
    ///   - sentence: The app's sentence.
    ///   - progress: How far along it is, from 0 to 1; 1 or more is reached.
    public init(_ sentence: Text, progress: Double) {
        self.init(sentence: sentence, spoken: nil, progress: progress)
    }

    private init(sentence: Text, spoken: SpokenTitle?, progress: Double) {
        self.sentence = sentence
        self.spoken = spoken
        self.progress = progress
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log

    /// The sentence over the bar.
    public var body: some View {
        let tokens = theme.components.thresholdNote
        let isReached = ThresholdNoteLook.isReached(progress)
        let tone = tokens.resolvedTone(isReached: isReached)
        Gauge(value: TrackLook.share(progress)) {
            HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xxSmall) {
                if isReached {
                    Icon(systemImage: ThresholdNoteLook.reachedSymbol, coloring: .tone(tone))
                }
                sentence
            }
        }
        .gaugeStyle(.capacity(tone: tone))
        .onChange(of: isReached) { _, isReached in
            ThresholdNoteLook.reachedChanged(
                to: isReached,
                spoken: spoken,
                locale: locale,
                announcer: announcer,
                events: ThresholdNoteEvents(log: log)
            )
        }
    }
}

/// Whether a threshold note's threshold is reached, how it shows, and what it announces: pure value code, which writes
/// only what its caller passes it.
enum ThresholdNoteLook {
    /// The symbol before the sentence once the threshold is reached.
    static let reachedSymbol = "checkmark.circle.fill"

    /// Whether `progress` reaches the threshold: 1 or more. A value that isn't a number never does.
    static func isReached(_ progress: Double) -> Bool {
        progress >= 1
    }

    /// What VoiceOver announces when the threshold is reached: the app's sentence where the kit can read it, or its
    /// own "Reached".
    static func announcement(_ spoken: SpokenTitle?, in locale: Locale) -> String {
        if let spoken {
            return spoken.resolved(in: locale)
        }
        var words = reached
        words.locale = locale
        return String(localized: words)
    }

    /// The threshold was reached, or no longer is: written to `events`, and announced through `announcer` when it's
    /// reached.
    @MainActor
    static func reachedChanged(
        to isReached: Bool,
        spoken: SpokenTitle?,
        locale: Locale,
        announcer: Announcer,
        events: ThresholdNoteEvents
    ) {
        events.reachedChanged(isReached)
        if isReached {
            announcer.announce(announcement(spoken, in: locale))
        }
    }

    /// "Reached": what VoiceOver announces when a threshold is reached and the app's sentence was a `Text`.
    static var reached: LocalizedStringResource {
        LocalizedStringResource(
            "Reached",
            bundle: #bundle,
            comment: """
                What VoiceOver announces when a note with a bar, such as one about how much more to add to a cart for \
                free delivery, fills up: the goal it counts towards is reached.
                """
        )
    }
}

/// What a threshold note writes to the log, under "ui.threshold-note": each time its threshold is reached, and each
/// time it no longer is. Never the sentence, an amount or the progress.
struct ThresholdNoteEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.threshold-note"

    /// Events written to `log`, under the threshold note's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The threshold was reached, or no longer is.
    func reachedChanged(_ isReached: Bool) {
        if isReached {
            log.debug("reached")
        } else {
            log.debug("belowAgain")
        }
    }
}

#Preview("Threshold note") {
    ThemesPreview {
        ThresholdNote(String("Add ₹149 more for free delivery"), progress: 0.7)
        ThresholdNote(String("You've got free delivery"), progress: 1)
    }
}
