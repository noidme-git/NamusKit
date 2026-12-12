import NamusKitCore
import SwiftUI

/// A row in a list of calls: who, which way and how it went, voice or video, how many times, and when; a tap calls
/// back, and Info shows the call's details.
///
/// ```swift
/// CallRow(call, image: photos[call.id]) {
///     callBack(call)
/// } onInfo: {
///     showDetails(call)
/// }
/// ```
///
/// - States: incoming or outgoing, as an arrow; answered, declined, unanswered or cancelled; missed, its name and
///   symbol in the tokens' tone, a filled symbol as well as a colour; voice or video, as a symbol; repeated, its count
///   in brackets after the name. The name wraps rather than being cut.
/// - Interactions: a tap on the row runs `onCall`; the Info button, or VoiceOver's "Info" action on the row, runs
///   `onInfo`.
///
/// VoiceOver reads the row as one button: the name, then "Missed video call", "3 times" and the date and time in full,
/// with "Info" among its actions; Voice Control answers to the name. Info is its own button too. Both show the theme's
/// focus ring and take taps over at least ``HitArea/minimumSize``. It writes to the log under "ui.call-row", at info,
/// a tap on the row, with the call's identifier redacted, and a tap on Info: never the name, the date or the length.
///
/// Don't use it for a call in progress: that's a ``CallHeader`` on the call's screen.
///
/// - Made of: an ``Avatar``, the name in the body text role with a ``CountText``, an ``Icon`` for how it went and one
///   for voice or video, a ``TimestampText`` in its compact style, and an ``IconButton`` for Info.
/// - Used by: an app's calls list.
public struct CallRow: View {
    private let call: CallSummary
    private let image: Image?
    private let onCall: () -> Void
    private let onInfo: () -> Void

    /// Creates a call row.
    ///
    /// - Parameters:
    ///   - call: The call, or calls in a row with one person, the row is for.
    ///   - image: Their picture, as the app loaded it from the call's image reference; nil, the default, shows
    ///     initials.
    ///   - onCall: What a tap on the row does: call back.
    ///   - onInfo: What Info does: show the call's details.
    public init(
        _ call: CallSummary,
        image: Image? = nil,
        onCall: @escaping () -> Void,
        onInfo: @escaping () -> Void
    ) {
        self.call = call
        self.image = image
        self.onCall = onCall
        self.onInfo = onInfo
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The row.
    public var body: some View {
        let events = CallRowEvents(log: log)
        HStack(spacing: theme.spacing.xSmall) {
            Button {
                Self.call(call, events: events, onCall: onCall)
            } label: {
                CallRowContent(call: call, image: image)
            }
            .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
            .viewAccessibility(CallRowLook.accessibility) { (_: CallRowLook.Action) in
                Self.showInfo(events: events, onInfo: onInfo)
            }
            IconButton(title: Text(CallRowLook.info), systemImage: "info.circle", style: .borderless, role: nil) {
                Self.showInfo(events: events, onInfo: onInfo)
            }
        }
    }

    /// What a tap on the row does: writes it, with the call's identifier redacted, then runs `onCall`.
    static func call(_ call: CallSummary, events: CallRowEvents, onCall: () -> Void) {
        events.tapped(id: call.id)
        onCall()
    }

    /// What Info does: writes it, then runs `onInfo`.
    static func showInfo(events: CallRowEvents, onInfo: () -> Void) {
        events.infoTapped()
        onInfo()
    }
}

/// The row's picture, name and count, how it went, and when.
private struct CallRowContent: View {
    let call: CallSummary
    let image: Image?

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let tokens = theme.components.callRow
        let look = CallRowLook(call)
        let tone: Tone? = look.isMissed ? tokens.resolvedMissedTone : nil
        HStack(spacing: tokens.spacing(in: theme)) {
            Avatar(call.name, image: image, colorSeed: call.colorSeed, size: tokens.resolvedAvatarSize)
                .environment(\.avatarsNamedAround, true)
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xxSmall) {
                    Text(verbatim: call.name)
                        .textLook(TextLook(.body, coloring: tone.map(TextLook.Coloring.tone)))
                    if call.shownCallCount > 1 {
                        CountText(call.shownCallCount, isParenthesized: true)
                            .textRole(.secondary)
                            .viewAccessibility(.reading(.kit(CallRowLook.times(call.shownCallCount))))
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xxSmall) {
                    Icon(
                        Text(look.words),
                        systemImage: look.systemImage,
                        coloring: tone.map(Icon.Coloring.tone) ?? .neutral
                    )
                    Icon(systemImage: look.kindSymbol)
                    TimestampText(call.date, style: .compact)
                }
                .textRole(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .textMarkRoom(.vertical)
        .frame(minHeight: theme.density.minimumRowHeight)
        .contentShape(.rect)
    }
}

/// What a call row shows of how a call went, and what VoiceOver hears of it: pure value code, which writes nothing to
/// the log.
struct CallRowLook: Equatable {
    /// The row's one named action.
    enum Action: Hashable, Sendable {
        /// Show the call's details.
        case info
    }

    /// How the call went, in words: "Missed video call".
    let words: LocalizedStringResource
    /// The symbol for which way it went and how: an arrow, a filled one for a missed call.
    let systemImage: String
    /// The symbol for voice or video.
    let kindSymbol: String
    /// Whether it was missed, which shows in a tone.
    let isMissed: Bool

    /// What a row shows of `call`.
    init(_ call: CallSummary) {
        let outcome = call.shownOutcome
        isMissed = outcome == .missed
        kindSymbol = call.hasVideo ? "video.fill" : "phone.fill"
        systemImage = switch (outcome, call.direction) {
        case (.missed, _): "arrow.down.left.circle.fill"
        case (_, .incoming): "arrow.down.left"
        case (_, .outgoing): "arrow.up.right"
        }
        words = Self.words(outcome, direction: call.direction, hasVideo: call.hasVideo)
    }

    /// What VoiceOver hears of the row's button, which reads its parts in turn: "Info" among its actions.
    static var accessibility: ViewAccessibility {
        ViewAccessibility(actions: [ViewAccessibility.NamedAction(.kit(info), runs: Action.info)])
    }

    /// How a call went, in words: whether it was answered, which way, and voice or video.
    static func words(
        _ outcome: CallSummary.Outcome,
        direction: CallSummary.Direction,
        hasVideo: Bool
    ) -> LocalizedStringResource {
        hasVideo ? videoWords(outcome, direction: direction) : voiceWords(outcome, direction: direction)
    }

    /// How a voice call went, in words: whether it was answered, and which way.
    private static func voiceWords(
        _ outcome: CallSummary.Outcome,
        direction: CallSummary.Direction
    ) -> LocalizedStringResource {
        switch (outcome, direction) {
        case (.missed, _):
            LocalizedStringResource(
                "Missed voice call",
                bundle: #bundle,
                comment: "How a call in a calls list went: a voice call to the person that nobody answered."
            )
        case (.declined, _):
            LocalizedStringResource(
                "Declined voice call",
                bundle: #bundle,
                comment: "How a call in a calls list went: a voice call that was turned down, by either person."
            )
        case (.unanswered, _):
            LocalizedStringResource(
                "Unanswered voice call",
                bundle: #bundle,
                comment: "How a call in a calls list went: a voice call the person made that wasn't answered."
            )
        case (.cancelled, _):
            LocalizedStringResource(
                "Cancelled voice call",
                bundle: #bundle,
                comment: "How a call in a calls list went: a voice call the person made and ended before an answer."
            )
        case (.answered, .incoming):
            LocalizedStringResource(
                "Incoming voice call",
                bundle: #bundle,
                comment: "How a call in a calls list went: a voice call to the person, answered."
            )
        case (.answered, .outgoing):
            LocalizedStringResource(
                "Outgoing voice call",
                bundle: #bundle,
                comment: "How a call in a calls list went: a voice call the person made, answered."
            )
        }
    }

    /// How a video call went, in words: whether it was answered, and which way.
    private static func videoWords(
        _ outcome: CallSummary.Outcome,
        direction: CallSummary.Direction
    ) -> LocalizedStringResource {
        switch (outcome, direction) {
        case (.missed, _):
            LocalizedStringResource(
                "Missed video call",
                bundle: #bundle,
                comment: "How a call in a calls list went: a video call to the person that nobody answered."
            )
        case (.declined, _):
            LocalizedStringResource(
                "Declined video call",
                bundle: #bundle,
                comment: "How a call in a calls list went: a video call that was turned down, by either person."
            )
        case (.unanswered, _):
            LocalizedStringResource(
                "Unanswered video call",
                bundle: #bundle,
                comment: "How a call in a calls list went: a video call the person made that wasn't answered."
            )
        case (.cancelled, _):
            LocalizedStringResource(
                "Cancelled video call",
                bundle: #bundle,
                comment: "How a call in a calls list went: a video call the person made and ended before an answer."
            )
        case (.answered, .incoming):
            LocalizedStringResource(
                "Incoming video call",
                bundle: #bundle,
                comment: "How a call in a calls list went: a video call to the person, answered."
            )
        case (.answered, .outgoing):
            LocalizedStringResource(
                "Outgoing video call",
                bundle: #bundle,
                comment: "How a call in a calls list went: a video call the person made, answered."
            )
        }
    }

    /// "3 times", as VoiceOver reads a row's count.
    static func times(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) times",
            bundle: #bundle,
            comment: """
                VoiceOver's reading of the count in brackets after a name in a calls list: how many calls in a row \
                the line stands for, such as 3 times. The one form is for a single call.
                """
        )
    }

    /// "Info".
    static var info: LocalizedStringResource {
        LocalizedStringResource(
            "Info",
            bundle: #bundle,
            comment: "The name of the button beside a call in a calls list that shows the call's details."
        )
    }
}

/// What a call row writes to the log, under "ui.call-row": a tap on the row, with the call's identifier redacted, and a
/// tap on Info. Never the name, the date or the length.
struct CallRowEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.call-row"

    /// Events written to `log`, under the call row's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the row for the call `id`, to call back.
    func tapped(id: String) {
        log.info("tapped id=\(redacted: id)")
    }

    /// A person asked for the call's details.
    func infoTapped() {
        log.info("infoTapped")
    }
}

#Preview("Call row") {
    let now = Date.now
    ThemesPreview {
        CallRow(
            CallSummary(id: "1", name: "Asha Rao", direction: .incoming, hasVideo: true, outcome: .missed, callCount: 3,
                        date: now.addingTimeInterval(-86_400)),
            onCall: {},
            onInfo: {}
        )
        CallRow(
            CallSummary(id: "2", name: "Ravi Kumar", direction: .outgoing, outcome: .answered, date: now,
                        duration: .seconds(272)),
            onCall: {},
            onInfo: {}
        )
    }
}
