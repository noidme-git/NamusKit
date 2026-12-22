import NamusKitCore
import SwiftUI

/// A deadline the app gives, with a timer symbol before the time left: for a deal, an auction or a request that
/// expires. It warns as the end nears, says so as it does, and shows the app's words once it has passed.
///
/// ```swift
/// Countdown(until: deal.end, endedText: Text("Deal ended"))
/// Countdown(until: request.expiry, endedText: Text("Request expired"), warningBelow: .seconds(10 * 60))
/// ```
///
/// The time counts down as ``CountdownText`` does, in the warning's colour once less than `warningBelow` is left (an
/// hour by default), and the symbol, a timer unless its ``CountdownTokens`` say otherwise, takes the same colour.
/// With Differentiate Without Color on, an hourglass leads the time once little is left. It shows only the end it's
/// given: it never makes one up, never restarts, and never moves an end to hurry anyone. It keeps room above and below
/// its words, the theme's smallest spacing grown with the text, so the marks Devanagari, Tamil and Telugu draw above
/// and below the line in the app's ended words stay inside it.
///
/// VoiceOver reads it as ``CountdownText`` does: "Time left", then the time left in words, then the app's words once
/// it's ended. When the countdown starts warning, and when it ends, while it shows, VoiceOver says so, "Ending soon"
/// and "Ended", once each; it never announces the ticks, and says nothing as the countdown appears.
///
/// It writes to the log under "ui.countdown", at debug: its phase as it appears and each change of phase, which the
/// time writes, and each announcement it posts, whether or not VoiceOver is running. Never its ticks or its end.
///
/// Don't use it to make people hurry: an end the app doesn't hold to is a dark pattern. Don't put several on one
/// screen that end together: each announces itself.
///
/// - Made of: an ``Icon`` in the phase's colour, and the face ``CountdownText`` draws, at the moments the same schedule
///   gives, so the two count and read alike, inside room for script marks.
/// - Used by: ``BidPanel``, ``DealCard``, and an app's deals, auctions and expiring requests.
public struct Countdown: View {
    private let end: Date
    private let warning: TimeInterval
    private let endedText: Text
    private let announces: Bool

    /// Creates a countdown.
    ///
    /// - Parameters:
    ///   - end: When the time runs out, as the app knows it.
    ///   - endedText: What shows once it has run out, in the app's words, such as "Deal ended".
    ///   - warningBelow: How much time left turns it the warning's colour: an hour by default; zero never warns.
    public init(until end: Date, endedText: Text, warningBelow: Duration = .seconds(3_600)) {
        self.init(until: end, endedText: endedText, warningBelow: warningBelow, announces: true)
    }

    /// Creates a countdown that says its phases only where it `announces`: a kit view drawn many times on one screen,
    /// such as a card in a grid whose deals end together, keeps it quiet, and VoiceOver reads its time on focus.
    init(until end: Date, endedText: Text, warningBelow: Duration, announces: Bool) {
        self.end = end
        warning = TokenSafety.seconds(warningBelow)
        self.endedText = endedText
        self.announces = announces
    }

    /// The countdown.
    public var body: some View {
        TimelineView(CountdownSchedule(end: end, step: .minute, warning: warning)) { context in
            CountdownLine(now: context.date, end: end, warning: warning, endedText: endedText, announces: announces)
        }
    }
}

/// A countdown at one moment: its symbol and time, and the announcement as its phase changes. ``Countdown`` draws it
/// at each moment its schedule gives; the tests draw it at a fixed one.
struct CountdownLine: View {
    let now: Date
    let end: Date
    let warning: TimeInterval
    let endedText: Text
    /// Whether VoiceOver hears its phase change, as ``Countdown`` says; its time is read on focus either way.
    var announces = true

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log

    var body: some View {
        let phase = CountdownPhase(now: now, end: end, warning: warning)
        let tokens = theme.components.countdown
        HStack(alignment: .firstTextBaseline, spacing: tokens.spacing(in: theme)) {
            Icon(systemImage: tokens.resolvedSystemImage, coloring: CountdownLook.iconColoring(phase))
            CountdownFace(now: now, end: end, warning: warning, endedText: endedText)
        }
        .textMarkRoom(.vertical)
        .onChange(of: phase) { _, phase in
            guard announces else { return }
            CountdownLook.announce(phase, in: locale, announcer: announcer, events: CountdownEvents(log: log))
        }
    }
}

/// What a countdown's symbol shows and what VoiceOver hears as its phase changes: pure value code, except
/// ``announce(_:in:announcer:events:)``, which announces through the environment's announcer and writes it.
enum CountdownLook {
    /// The symbol's colour in `phase`: the warning's once little is left, the colour for marks otherwise.
    static func iconColoring(_ phase: CountdownPhase) -> Icon.Coloring {
        phase == .endingSoon ? .warning : .neutral
    }

    /// What VoiceOver says as a countdown moves to `phase`: "Ending soon", "Ended", or nothing as it runs.
    static func announcement(for phase: CountdownPhase) -> LocalizedStringResource? {
        switch phase {
        case .running:
            nil
        case .endingSoon:
            LocalizedStringResource(
                "Ending soon",
                bundle: #bundle,
                comment: "What VoiceOver says once, when a countdown to a deal or an auction has little time left."
            )
        case .ended:
            LocalizedStringResource(
                "countdown.ended",
                defaultValue: "Ended",
                bundle: #bundle,
                comment: "What VoiceOver says once, when a countdown to a deal or an auction runs out."
            )
        }
    }

    /// Announces through `announcer` that the countdown moved to `phase`, in `locale`, which VoiceOver says if it's
    /// running, and writes it to `events`; nothing for a phase that isn't announced.
    @MainActor
    static func announce(
        _ phase: CountdownPhase,
        in locale: Locale,
        announcer: Announcer,
        events: CountdownEvents
    ) {
        guard var words = announcement(for: phase) else { return }
        words.locale = locale
        events.announced(phase)
        announcer.announce(String(localized: words))
    }
}

#Preview("Countdown") {
    @Previewable @State var start = Date.now
    ThemesPreview {
        VStack(alignment: .leading) {
            Countdown(until: start.addingTimeInterval(3 * 60 * 60), endedText: Text(verbatim: "Deal ended"))
            Countdown(until: start.addingTimeInterval(30 * 60), endedText: Text(verbatim: "Deal ended"))
            Countdown(until: start.addingTimeInterval(-60), endedText: Text(verbatim: "Deal ended"))
            Countdown(until: start.addingTimeInterval(30 * 60), endedText: Text(verbatim: "Deal ended"))
                .componentTokens(\.countdown, CountdownTokens(systemImage: "clock"))
        }
    }
}
