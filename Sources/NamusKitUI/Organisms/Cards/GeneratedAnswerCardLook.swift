import NamusKitCore
import SwiftUI

/// What a generated answer card shows in each phase, where VoiceOver goes, how it draws the ratings, and what its
/// buttons do.
///
/// Pure value code but ``shown(_:events:)``, ``rate(_:in:events:)`` and ``retry(events:action:)``, which write to the
/// log.
enum GeneratedAnswerCardLook {
    /// A part of the card, in the order it's laid out and read.
    enum Part: Hashable, Sendable {
        /// The app's disclosure, such as "AI-generated".
        case disclosure
        /// Placeholder lines while no words have come.
        case placeholder
        /// The answer's words.
        case answer
        /// What the answer cites, in the app's views.
        case citations
        /// The app's ratings.
        case feedback
        /// The app's words for a failure.
        case failure
        /// Try Again.
        case retry
    }

    /// The parts the card shows in `phase`: always the disclosure first; placeholder lines while generating; the
    /// words as they stream; once done, the words, what they cite and, where the app gives them, its ratings; after a
    /// failure, the app's words and, where the app can try again, Try Again. A failure without words shows nothing at
    /// all.
    static func parts(of phase: GeneratedAnswerPhase, canRetry: Bool, hasFeedback: Bool) -> [Part] {
        switch phase {
        case .generating: [.disclosure, .placeholder]
        case .streaming: [.disclosure, .answer]
        case .done: [.disclosure, .answer, .citations] + (hasFeedback ? [.feedback] : [])
        case .failed(let words): words == nil ? [] : [.disclosure, .failure] + (canRetry ? [.retry] : [])
        }
    }

    /// Whether VoiceOver moves to the part of `new` as the phase turns from `old`: only where it was on the part of
    /// `old` people wait on (`wasFocused`), the placeholder or the words as they stream, which goes as the phase
    /// turns. It follows them to the words as they start, then to the answer once it's done, so it's read whole once.
    /// Never as the words grow, which read them again and again; nor on a card that appears done; nor from anywhere
    /// else VoiceOver is, such as the results under the card, where people would lose their place.
    static func movesFocus(
        from old: GeneratedAnswerPhase.Kind?,
        to new: GeneratedAnswerPhase.Kind,
        wasFocused: Bool
    ) -> Bool {
        guard wasFocused else { return false }
        switch new {
        case .streaming: return old == .generating
        case .done: return old == .generating || old == .streaming
        case .generating, .failed: return false
        }
    }

    /// What VoiceOver hears of the answer's words: while they stream, they're read as they stand when people go to
    /// them, with "In progress" as their value; once done, as they are.
    static func answerAccessibility(isStreaming: Bool) -> ViewAccessibility {
        isStreaming ? ViewAccessibility(value: InProgressAnnouncement.value) : ViewAccessibility()
    }

    /// How a rating is drawn: the one chosen on the accent's quiet surface, the others their symbols alone.
    static func feedbackStyle(isChosen: Bool) -> IconButton.Style {
        isChosen ? .secondary : .borderless
    }

    /// How a rating the app gave no symbol is drawn.
    enum WordsFeedbackEmphasis: Hashable, Sendable {
        /// On the accent's quiet surface, as a chosen symbol is.
        case quietSurface
        /// As its words alone.
        case words
    }

    /// How a rating in words is drawn: the one chosen on the accent's quiet surface, as a chosen symbol is, so the
    /// choice shows by its shape and not to VoiceOver alone; the others as their words.
    static func wordsFeedbackEmphasis(isChosen: Bool) -> WordsFeedbackEmphasis {
        isChosen ? .quietSurface : .words
    }

    /// What VoiceOver adds to a rating's own name: selected, for the one chosen.
    static func feedbackAccessibility(isChosen: Bool) -> ViewAccessibility {
        ViewAccessibility(traits: isChosen ? .isSelected : [])
    }

    /// Writes `kind` to `events` as it shows.
    static func shown(_ kind: GeneratedAnswerPhase.Kind, events: GeneratedAnswerCardEvents) {
        events.phase(kind)
    }

    /// What choosing the app's rating `id` among `feedback` does: writes its place to `events`, then runs it; nothing
    /// where the ratings no longer hold it, so ratings that changed never run one in place of another.
    @MainActor
    static func rate(_ id: MenuAction.ID, in feedback: [MenuAction], events: GeneratedAnswerCardEvents) {
        guard let index = feedback.firstIndex(where: { $0.id == id }) else { return }
        events.rated(index: index)
        feedback[index].perform()
    }

    /// What Try Again does: writes it to `events`, then runs the app's `action`.
    @MainActor
    static func retry(events: GeneratedAnswerCardEvents, action: () -> Void) {
        events.retried()
        action()
    }

    /// What VoiceOver hears of a rating drawn in words, for one the app gave no symbol: its title, as a button, which
    /// Voice Control answers to. Activating it runs it through the card, as a tap does, so it's written alike.
    static func wordsFeedbackAccessibility(_ item: MenuAction, isChosen: Bool) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.given(item.title)),
            traits: isChosen ? .isSelected : [],
            activation: ViewAccessibility.ActionValue(GeneratedAnswerCardAction.rate(item.id)),
            inputLabels: [.given(item.title)]
        )
    }

    /// What VoiceOver hears of Try Again: the kit's words, as a button, which Voice Control answers to. Activating it
    /// runs it through the card, as a tap does, so it's written alike.
    static var retryAccessibility: ViewAccessibility {
        ViewAccessibility(
            label: .words(.kit(KitWords.tryAgain)),
            activation: ViewAccessibility.ActionValue(GeneratedAnswerCardAction.retry),
            inputLabels: [.kit(KitWords.tryAgain)]
        )
    }

    /// What VoiceOver hears of the card as a whole: its parts, each with its own words, in the order they're laid out,
    /// the disclosure first.
    static let accessibility = ViewAccessibility(element: .container)
}

/// What activating one of a generated answer card's buttons asks for, through VoiceOver, Voice Control or Full
/// Keyboard Access.
enum GeneratedAnswerCardAction: Hashable, Sendable {
    /// Choose the app's rating with this identifier.
    case rate(MenuAction.ID)
    /// Try again.
    case retry
}

/// What a generated answer card writes to the log, under "ui.generated-answer-card": each phase it shows, by name, and
/// what people tap. Never the answer, its length, or the app's words.
struct GeneratedAnswerCardEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.generated-answer-card"

    /// Events written to `log`, under the card's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The card shows `kind`, as it appears or as the phase changes.
    func phase(_ kind: GeneratedAnswerPhase.Kind) {
        log.debug("phase name=\(public: kind.name)")
    }

    /// A person chose the rating at `index` among the app's.
    func rated(index: Int) {
        log.info("rated index=\(index)")
    }

    /// A person tapped Try Again.
    func retried() {
        log.info("retried")
    }
}

/// A generated answer card's sizes, from the theme: the room above and below the parts, and the placeholder lines.
struct GeneratedAnswerCardMetrics {
    /// The space between the card's parts.
    let spacing: CGFloat
    /// How far short of the card's width the last placeholder line stops, so the lines read as words.
    let lastLineInset: CGFloat

    /// The sizes in `theme`.
    init(in theme: ResolvedTheme) {
        spacing = theme.spacing.small
        lastLineInset = theme.spacing.xxxLarge
    }
}
