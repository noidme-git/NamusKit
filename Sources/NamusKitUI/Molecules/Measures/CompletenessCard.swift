import NamusKitCore
import SwiftUI

/// How complete something is, as a ring with its percentage, and the one next step that completes it more: "60%,
/// Add photos" on a profile, a listing or a setup.
///
/// The ring fills with the value the app gives, from 0 to 1, in the tokens' tone, with the percentage inside it and
/// the kit's "Complete" under it. Beside it, the next step is a button in the app's words. At 1 it's complete: the
/// ring turns the complete tone, and the button gives way to a checkmark and the kit's "All done", so completion never
/// shows by colour alone. At the accessibility text sizes the button goes under the ring, so neither is squeezed.
///
/// ```swift
/// CompletenessCard(value: profile.completeness, nextStep: "Add photos") {
///     showPhotoPicker()
/// }
/// ```
///
/// - States: by value, with a next step; complete.
/// - Interactions: a tap on the next step runs `action`.
///
/// VoiceOver reads the card as a group named "Complete": the ring as one element, "Complete, 60 percent", rounded down
/// so it says 100 only once it's complete; then the next step as a button, or "All done", the checkmark beside it
/// left out. When it becomes complete while it shows,
/// VoiceOver announces "All done". The button shows the theme's focus ring and takes taps over at least
/// ``HitArea/minimumSize``. It writes to the log under "ui.completeness-card": at debug, the quarter it shows as it
/// appears and as that changes, 0 to 3, or 4 once complete, never the value itself; and at info, a tap on the next
/// step, never its words.
///
/// Don't use it for progress people wait on: that's a `ProgressView`. Give one next step, the one that adds most.
///
/// - Made of: a `Gauge` in ``RingGaugeStyle``, the next step in ``TextButtonStyle``, an ``Icon`` checkmark, on the
///   card surface, from ``CompletenessCardTokens``.
/// - Used by: an app's profile and setup screens.
public struct CompletenessCard: View {
    private let value: Double
    private let nextStep: Text
    private let action: () -> Void

    /// Creates a completeness card whose next step is looked up in the app's strings.
    ///
    /// - Parameters:
    ///   - value: How complete it is, from 0 to 1; 1 or more is complete.
    ///   - nextStepKey: The next step, such as "Add photos".
    ///   - action: What a tap on the next step does.
    public init(value: Double, nextStep nextStepKey: LocalizedStringKey, action: @escaping () -> Void) {
        self.init(value: value, nextStep: Text(nextStepKey), action: action)
    }

    /// Creates a completeness card whose next step is a localized string resource, such as one from a package's
    /// bundle.
    ///
    /// - Parameters:
    ///   - value: How complete it is, from 0 to 1; 1 or more is complete.
    ///   - nextStepResource: The next step.
    ///   - action: What a tap on the next step does.
    @_disfavoredOverload
    public init(value: Double, nextStep nextStepResource: LocalizedStringResource, action: @escaping () -> Void) {
        self.init(value: value, nextStep: Text(nextStepResource), action: action)
    }

    /// Creates a completeness card whose next step is shown as it is.
    ///
    /// - Parameters:
    ///   - value: How complete it is, from 0 to 1; 1 or more is complete.
    ///   - nextStep: The next step.
    ///   - action: What a tap on the next step does.
    @_disfavoredOverload
    public init<NextStep: StringProtocol>(value: Double, nextStep: NextStep, action: @escaping () -> Void) {
        self.init(value: value, nextStep: Text(nextStep), action: action)
    }

    /// Creates a completeness card whose next step is a `Text`.
    ///
    /// - Parameters:
    ///   - value: How complete it is, from 0 to 1; 1 or more is complete.
    ///   - nextStep: The next step.
    ///   - action: What a tap on the next step does.
    public init(value: Double, nextStep: Text, action: @escaping () -> Void) {
        self.value = value
        self.nextStep = nextStep
        self.action = action
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log

    /// The ring and the next step, on a card.
    public var body: some View {
        let tokens = theme.components.completenessCard
        let quarter = CompletenessCardLook.quarter(value)
        let isComplete = quarter == CompletenessCardLook.completeQuarter
        let tone = tokens.resolvedTone(isComplete: isComplete)
        let layout = theme.sideBySideLayout(
            spacing: tokens.spacing(in: theme),
            stackedSpacing: tokens.spacing(in: theme)
        )
        layout {
            Gauge(value: TrackLook.share(value)) {
                Text(CompletenessCardLook.complete)
            } currentValueLabel: {
                PercentReading.spokenText(value)
            }
            .gaugeStyle(.ring(tone: tone))
            .controlSize(tokens.resolvedGaugeControlSize)
            if isComplete {
                // One part of the layout, so the checkmark stays beside its words, and goes under the ring with
                // them at the accessibility sizes.
                HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xxSmall) {
                    Icon(systemImage: CompletenessCardLook.completeSymbol, coloring: .tone(tone))
                        .textRole(.headline)
                        .viewAccessibility(.hidden)
                    Text(CompletenessCardLook.allDone)
                        .textRole(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Button {
                    CompletenessCardLook.tapNextStep(events: CompletenessCardEvents(log: log), action: action)
                } label: {
                    nextStep
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(TextButtonStyle())
            }
        }
        .padding(theme.spacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(.card)
        .viewAccessibility(CompletenessCardLook.accessibility)
        .logsShowing(quarter, as: CompletenessCardEvents.self)
        .onChange(of: isComplete) { _, isComplete in
            if isComplete {
                CompletenessCardLook.completed(locale: locale, announcer: announcer)
            }
        }
    }
}

/// What a completeness card shows of a value, what VoiceOver hears of it, and what its next step does: pure value code,
/// which writes only what its caller passes it.
enum CompletenessCardLook {
    /// What VoiceOver hears of the card: a group named "Complete", whose ring and button keep their own words.
    static var accessibility: ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.kit(complete)))
    }
    /// The symbol beside "All done".
    static let completeSymbol = "checkmark.seal.fill"
    /// The quarter a complete card shows: one past the last quarter of the ring.
    static let completeQuarter = 4

    /// The quarter of the ring `value` fills, as the log writes it: 0 to 3 below complete, 4 once complete. A value
    /// that isn't a number shows 0.
    static func quarter(_ value: Double) -> Int {
        let share = TrackLook.share(value)
        return share >= 1 ? completeQuarter : min(Int(share * 4), completeQuarter - 1)
    }

    /// What a tap on the next step does: writes it to `events`, then runs `action`.
    static func tapNextStep(events: CompletenessCardEvents, action: () -> Void) {
        events.nextStepTapped()
        action()
    }

    /// The card became complete while it showed: "All done" announced in `locale` through `announcer`. The log has it
    /// from the change of quarter.
    @MainActor
    static func completed(locale: Locale, announcer: Announcer) {
        var words = allDone
        words.locale = locale
        announcer.announce(String(localized: words))
    }

    /// "Complete": the word under a completeness card's ring, keyed, since the English is a verb too.
    static var complete: LocalizedStringResource {
        LocalizedStringResource(
            "completeness-card.complete",
            defaultValue: "Complete",
            bundle: #bundle,
            comment: """
                An adjective, not a verb: the word under a ring that shows how complete something is, such as a \
                profile, with its percentage inside the ring: read as 60 percent complete.
                """
        )
    }

    /// "All done": what a complete card says, and what VoiceOver announces as it becomes complete.
    static var allDone: LocalizedStringResource {
        LocalizedStringResource(
            "All done",
            bundle: #bundle,
            comment: """
                What a card that shows how complete something is, such as a profile, says once it's complete, in \
                place of the next step to take; VoiceOver announces it too as it becomes complete.
                """
        )
    }
}

/// What a completeness card writes to the log, under "ui.completeness-card": the quarter it shows as it appears and as
/// that changes, and a tap on the next step. Never the value or the next step's words.
struct CompletenessCardEvents: ShowingEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.completeness-card"

    /// Events written to `log`, under the completeness card's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The card appeared, showing `quarter`.
    func appeared(_ quarter: Int) {
        log.debug("shown quarter=\(quarter)")
    }

    /// The quarter it shows changed to `quarter`.
    func changed(_ quarter: Int) {
        log.debug("changed quarter=\(quarter)")
    }

    /// The card went.
    func disappeared() {
        log.debug("disappeared")
    }

    /// A person tapped the next step.
    func nextStepTapped() {
        log.info("nextStepTapped")
    }
}

#Preview("Completeness card") {
    ThemesPreview {
        CompletenessCard(value: 0.6, nextStep: String("Add photos")) {}
        CompletenessCard(value: 1, nextStep: String("Add photos")) {}
    }
}
