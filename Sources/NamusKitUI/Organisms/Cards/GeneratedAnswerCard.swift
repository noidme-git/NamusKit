import NamusKitCore
import SwiftUI

/// An answer the app's model wrote, above search results or in a product's questions: the app's disclosure first,
/// then the answer as it's written, what it cites, and the app's ratings.
///
/// The kit never asks a model, sends the answer anywhere or keeps it: the app passes its ``GeneratedAnswerPhase`` with
/// the words as they come. The app's disclosure, such as "AI-generated", always comes first, so nobody takes the
/// answer for a person's. While the app waits, placeholder lines stand for the words; while it streams, the words
/// show as they grow; once done, they show cut to a few lines with Read More, then what the answer cites, in the
/// app's own views, such as ``ProductCard``s or ``LinkCard``s, then the app's ratings, such as Helpful and Not
/// helpful, as ``IconButton``s of their symbols, or as their words where the app gives no symbol, the one chosen on
/// its quiet surface. Where no answer came, the app's words show with Try Again, where the app can try again; or,
/// with no words, nothing shows at all.
///
/// ```swift
/// GeneratedAnswerCard(
///     disclosure: Highlight(Text("AI-generated"), systemImage: "sparkles"),
///     phase: answer.phase,
///     feedback: [
///         MenuAction(id: "up", "Helpful", systemImage: "hand.thumbsup") { rate(.up) },
///         MenuAction(id: "down", "Not helpful", systemImage: "hand.thumbsdown") { rate(.down) }
///     ],
///     chosenFeedback: answer.rating?.id,
///     onRetry: { answer.ask() },
///     citations: {
///         ForEach(answer.cited) { product in
///             ProductCard(product)
///         }
///     }
/// )
/// ```
///
/// - States: generating; streaming; done, rated or not; failed, with the app's words or showing nothing.
/// - Interactions: a rating runs the app's action; Try Again runs `onRetry`; Read More shows the words whole; what
///   the answer cites acts as the app's views do.
///
/// VoiceOver reads the disclosure first, then the answer. While the words stream they're read as they stand when
/// people go to them, with "In progress" as their value, and never announced word by word. Where VoiceOver is on the
/// part people wait on, the placeholder or the words as they stream, it follows them as that part goes: to the words
/// as they start, then to the answer once it's done, so it's read whole once. From anywhere else, such as the results
/// under the card, it stays where people are. Each rating is a button named by the app's title, the one chosen read as
/// selected. Every part wraps and grows with Dynamic Type, and starts at the
/// leading edge, so the card mirrors in right-to-left languages.
///
/// It writes to the log under "ui.generated-answer-card": at debug each phase it shows, by name; at info a rating
/// chosen, by its place, and Try Again. Never the answer, its length, or the app's words. Its buttons and Read More
/// write their own; what it cites writes as the app's views do.
///
/// Don't use it for a person's answer, such as a seller's to a question: that's a ``QuestionAnswerRow``.
///
/// - Made of: the disclosure in a highlight's label, ``SkeletonBlock``s under `skeleton(_:)`, the words in a text role
///   or as ``ExpandableText``, the app's citations, ``IconButton``s or `Button`s in ``TextButtonStyle`` or, the one
///   chosen, ``SecondaryButtonStyle`` for the ratings, and a `Button` in ``SecondaryButtonStyle`` for Try Again, on
///   the card `surface(_:)`.
/// - Used by: an app's search results and product questions.
public struct GeneratedAnswerCard<Citations: View>: View {
    private let disclosure: Highlight
    private let phase: GeneratedAnswerPhase
    private let feedback: [MenuAction]
    private let chosenFeedback: MenuAction.ID?
    private let onRetry: (() -> Void)?
    private let citations: Citations

    /// Creates the card for an answer the app's model writes.
    ///
    /// - Parameters:
    ///   - disclosure: The app's words that say the answer was generated, such as "AI-generated", shown first.
    ///   - phase: Where the answer is, with its words as they come.
    ///   - feedback: The app's ratings, such as Helpful and Not helpful, each drawn by its symbol, or its title where
    ///     it has none, once the answer is done; none by default.
    ///   - chosenFeedback: The identifier of the rating the person chose, drawn and read as chosen; nil, the default,
    ///     for none.
    ///   - onRetry: What Try Again does after a failure, such as asking again; nil, the default, shows no Try Again.
    ///   - citations: What the answer cites, in the app's views, shown once it's done.
    public init(
        disclosure: Highlight,
        phase: GeneratedAnswerPhase,
        feedback: [MenuAction] = [],
        chosenFeedback: MenuAction.ID? = nil,
        onRetry: (() -> Void)? = nil,
        @ViewBuilder citations: () -> Citations
    ) {
        self.disclosure = disclosure
        self.phase = phase
        self.feedback = feedback
        self.chosenFeedback = chosenFeedback
        self.onRetry = onRetry
        self.citations = citations()
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    /// The phase whose part VoiceOver is on: the placeholder while generating, the words as they stream, the answer
    /// once done; nil where VoiceOver is anywhere else.
    @AccessibilityFocusState private var focusedPhase: GeneratedAnswerPhase.Kind?

    /// The card, or nothing after a failure without words.
    public var body: some View {
        let metrics = GeneratedAnswerCardMetrics(in: theme)
        let events = GeneratedAnswerCardEvents(log: log)
        let parts = GeneratedAnswerCardLook.parts(of: phase, canRetry: onRetry != nil, hasFeedback: !feedback.isEmpty)
        // A stack that's there in every phase, so a phase that draws nothing is still written as it shows, and a card
        // that turns to nothing still sees the change.
        VStack(spacing: 0) {
            if !parts.isEmpty {
                VStack(alignment: .leading, spacing: metrics.spacing) {
                    ForEach(parts, id: \.self) { part in
                        self.part(part, metrics: metrics, events: events)
                    }
                }
                .padding(theme.spacing.medium)
                .frame(maxWidth: .infinity, alignment: .leading)
                .surface(.card)
                .viewAccessibility(GeneratedAnswerCardLook.accessibility)
            }
        }
        .onAppear {
            show(phase.kind, from: nil, events: events)
        }
        .onChange(of: phase.kind) { old, new in
            show(new, from: old, events: events)
        }
    }

    @ViewBuilder
    private func part(
        _ part: GeneratedAnswerCardLook.Part,
        metrics: GeneratedAnswerCardMetrics,
        events: GeneratedAnswerCardEvents
    ) -> some View {
        switch part {
        case .disclosure:
            HighlightLabel(highlight: disclosure)
        case .placeholder:
            VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
                SkeletonBlock()
                SkeletonBlock()
                SkeletonBlock()
                    .padding(.trailing, metrics.lastLineInset)
            }
            .skeleton(true)
            .accessibilityFocused($focusedPhase, equals: .generating)
        case .answer:
            answer
        case .citations:
            citations
        case .feedback:
            FlowLayout(alignment: .leading, spacing: theme.spacing.xSmall, lineSpacing: theme.spacing.xSmall) {
                ForEach(feedback) { item in
                    rating(item, events: events)
                }
            }
        case .failure:
            if case .failed(let words?) = phase {
                words
                    .textRole(.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .retry:
            Button {
                retry(events: events)
            } label: {
                Text(KitWords.tryAgain)
            }
            .buttonStyle(SecondaryButtonStyle())
            .viewAccessibility(GeneratedAnswerCardLook.retryAccessibility) { (_: GeneratedAnswerCardAction) in
                retry(events: events)
            }
        }
    }

    /// The answer's words: as they grow while they stream, then cut with Read More once done.
    @ViewBuilder private var answer: some View {
        switch phase {
        case .streaming(let words):
            words
                .textRole(.body)
                .fixedSize(horizontal: false, vertical: true)
                .viewAccessibility(GeneratedAnswerCardLook.answerAccessibility(isStreaming: true))
                .accessibilityFocused($focusedPhase, equals: .streaming)
        case .done(let words):
            ExpandableText(words)
                .accessibilityFocused($focusedPhase, equals: .done)
        case .generating, .failed:
            EmptyView()
        }
    }

    /// The app's rating `item`: its symbol, or its title where it has none, the one chosen drawn and read as chosen.
    @ViewBuilder
    private func rating(_ item: MenuAction, events: GeneratedAnswerCardEvents) -> some View {
        let isChosen = item.id == chosenFeedback
        let wordsAccessibility = GeneratedAnswerCardLook.wordsFeedbackAccessibility(item, isChosen: isChosen)
        let wordsEmphasis = GeneratedAnswerCardLook.wordsFeedbackEmphasis(isChosen: isChosen)
        if let systemImage = item.systemImage {
            IconButton(
                item.title,
                systemImage: systemImage,
                style: GeneratedAnswerCardLook.feedbackStyle(isChosen: isChosen),
                role: item.role
            ) {
                GeneratedAnswerCardLook.rate(item.id, in: feedback, events: events)
            }
            .viewAccessibility(GeneratedAnswerCardLook.feedbackAccessibility(isChosen: isChosen))
        } else {
            MenuActionButton(item: item) {
                GeneratedAnswerCardLook.rate(item.id, in: feedback, events: events)
            }
            .buttonStyle(RatingWordsButtonStyle(emphasis: wordsEmphasis))
            .viewAccessibility(wordsAccessibility) { (action: GeneratedAnswerCardAction) in
                if case .rate(let id) = action {
                    GeneratedAnswerCardLook.rate(id, in: feedback, events: events)
                }
            }
        }
    }

    /// What Try Again does: writes it, then runs the app's `onRetry`.
    private func retry(events: GeneratedAnswerCardEvents) {
        GeneratedAnswerCardLook.retry(events: events) {
            onRetry?()
        }
    }

    /// Writes `kind` as it shows, turned from `old`, and moves VoiceOver on to its part where VoiceOver was on the
    /// part of `old` people waited on.
    private func show(
        _ kind: GeneratedAnswerPhase.Kind,
        from old: GeneratedAnswerPhase.Kind?,
        events: GeneratedAnswerCardEvents
    ) {
        GeneratedAnswerCardLook.shown(kind, events: events)
        let wasFocused = old != nil && focusedPhase == old
        if GeneratedAnswerCardLook.movesFocus(from: old, to: kind, wasFocused: wasFocused) {
            focusedPhase = kind
        }
    }
}

/// How a rating the app gave no symbol is drawn: on the accent's quiet surface, as a chosen symbol is, or as words
/// alone, as ``GeneratedAnswerCardLook/wordsFeedbackEmphasis(isChosen:)`` says.
private struct RatingWordsButtonStyle: ButtonStyle {
    let emphasis: GeneratedAnswerCardLook.WordsFeedbackEmphasis

    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        switch emphasis {
        case .quietSurface: SecondaryButtonStyle().makeBody(configuration: configuration)
        case .words: TextButtonStyle().makeBody(configuration: configuration)
        }
    }
}

extension GeneratedAnswerCard where Citations == EmptyView {
    /// Creates the card for an answer that cites nothing.
    ///
    /// - Parameters:
    ///   - disclosure: The app's words that say the answer was generated, such as "AI-generated", shown first.
    ///   - phase: Where the answer is, with its words as they come.
    ///   - feedback: The app's ratings, shown once the answer is done; none by default.
    ///   - chosenFeedback: The identifier of the rating the person chose; nil, the default, for none.
    ///   - onRetry: What Try Again does after a failure; nil, the default, shows no Try Again.
    public init(
        disclosure: Highlight,
        phase: GeneratedAnswerPhase,
        feedback: [MenuAction] = [],
        chosenFeedback: MenuAction.ID? = nil,
        onRetry: (() -> Void)? = nil
    ) {
        self.init(
            disclosure: disclosure,
            phase: phase,
            feedback: feedback,
            chosenFeedback: chosenFeedback,
            onRetry: onRetry,
            citations: { EmptyView() }
        )
    }
}

#Preview {
    ThemesPreview {
        VStack(spacing: 16) {
            GeneratedAnswerCard(
                disclosure: Highlight(Text(verbatim: "AI-generated"), systemImage: "sparkles"),
                phase: .generating
            )
            GeneratedAnswerCard(
                disclosure: Highlight(Text(verbatim: "AI-generated"), systemImage: "sparkles"),
                phase: .done(Text(verbatim: "Trail shoes with a deep tread grip best on wet rock.")),
                feedback: [
                    MenuAction(id: "up", String("Helpful"), systemImage: "hand.thumbsup") {},
                    MenuAction(id: "down", String("Not helpful"), systemImage: "hand.thumbsdown") {}
                ],
                chosenFeedback: "up",
                citations: { Text(verbatim: "Trail running shoes") }
            )
        }
        .frame(width: 340)
    }
}
