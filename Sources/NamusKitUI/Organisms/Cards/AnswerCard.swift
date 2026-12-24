import NamusKitCore
import SwiftUI

/// A person's answer to a question on their profile, such as "The way to win me over", with a heart that likes the
/// answer and a button that starts a comment on it: the cards a dating or matchmaking profile shows between its photos.
///
/// The app passes the question and the answer: words, which show cut to a few lines with Read More, or its own view
/// of a voice clip, a video or a poll, such as a ``VoiceClipPlayer``, a ``MediaThumbnail`` or a ``PollCard``. Given
/// `isLiked`, a heart likes the answer, filled while it's liked. Given `onComment`, Comment runs the app's action,
/// such as opening its ``Composer`` with a ``QuoteBar`` of the answer, so the comment goes with a like. The card draws
/// on the card surface, inset by the theme's spacing, and the heart's tone comes from ``AnswerCardTokens``.
///
/// ```swift
/// AnswerCard(Text(prompt.question), answer: Text(verbatim: prompt.answer), isLiked: $isLiked) {
///     startComment(on: prompt)
/// }
/// AnswerCard(Text(prompt.question), isLiked: $isLiked) {
///     VoiceClipPlayer(clip)
/// }
/// ```
///
/// - States: liked or not; with or without the heart and Comment; an answer in words, cut or whole, or the app's
///   own view.
/// - Interactions: the heart likes the answer or takes the like back; Comment runs `onComment`; Read More shows the
///   words whole.
///
/// VoiceOver reads the question as a heading, so the headings rotor moves from one answer to the next, then the
/// answer, then Comment, then the heart, as a toggle named Like, selected while it's liked, each its own element, in
/// the order they're laid out. Every part wraps and grows with Dynamic Type, and starts at the leading edge, so the
/// card mirrors in right-to-left languages.
///
/// It writes to the log under "ui.answer-card", at info, a like given or taken back and a tap on Comment. Never the
/// question or the answer. Its parts write their own: the heart and Comment their taps, Read More its own.
///
/// Don't use it for facts about a person, such as their height: those are a ``FactList`` in a ``ProfileSection``.
///
/// - Made of: the question in a text role, the answer as ``ExpandableText`` or the app's view, a `Toggle` in the
///   ``SymbolToggleStyle`` and an ``IconButton``, on the card `surface(_:)`.
/// - Used by: an app's profiles, between the photos.
public struct AnswerCard<Answer: View>: View {
    private let question: Text
    private let isLiked: Binding<Bool>?
    private let answer: Answer
    private let onComment: (() -> Void)?

    /// Creates a card for an answer the app draws, such as a voice clip, a video or a poll.
    ///
    /// - Parameters:
    ///   - question: The question the person answered.
    ///   - isLiked: Whether the person using the app likes the answer, which the heart changes; nil, the default,
    ///     shows no heart.
    ///   - answer: The answer, such as a ``VoiceClipPlayer``.
    ///   - onComment: What Comment does, such as opening a composer with a quote of the answer; nil, the default,
    ///     shows no Comment button.
    public init(
        _ question: Text,
        isLiked: Binding<Bool>? = nil,
        @ViewBuilder answer: () -> Answer,
        onComment: (() -> Void)? = nil
    ) {
        self.question = question
        self.isLiked = isLiked
        self.answer = answer()
        self.onComment = onComment
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The card.
    public var body: some View {
        let events = AnswerCardEvents(log: log)
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            question
                .textRole(.headline)
                .fixedSize(horizontal: false, vertical: true)
                .viewAccessibility(AnswerCardLook.questionAccessibility(question))
            answer
            if isLiked != nil || onComment != nil {
                controls(events: events)
            }
        }
        .padding(theme.spacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(.card)
        .viewAccessibility(AnswerCardLook.cardAccessibility)
    }

    /// Comment, then the heart, at the trailing edge.
    private func controls(events: AnswerCardEvents) -> some View {
        HStack(spacing: theme.spacing.small) {
            Spacer(minLength: 0)
            if let onComment {
                IconButton(Text(AnswerCardLook.commentWords), systemImage: AnswerCardLook.commentSymbol) {
                    AnswerCardLook.comment(events: events, onComment: onComment)
                }
            }
            if let isLiked {
                Toggle(isOn: AnswerCardLook.liked(isLiked, events: events)) {
                    Text(KitWords.like)
                }
                .toggleStyle(.symbol(AnswerCardLook.likeSymbol, tone: AnswerCardLook.likeTone(in: theme)))
            }
        }
    }
}

extension AnswerCard where Answer == ExpandableText {
    /// Creates a card for an answer in words, cut to a few lines with Read More.
    ///
    /// - Parameters:
    ///   - question: The question the person answered.
    ///   - answer: Their answer, which is their own words: pass it with `Text(verbatim:)`.
    ///   - isLiked: Whether the person using the app likes the answer, which the heart changes; nil, the default,
    ///     shows no heart.
    ///   - onComment: What Comment does, such as opening a composer with a quote of the answer; nil, the default,
    ///     shows no Comment button.
    public init(_ question: Text, answer: Text, isLiked: Binding<Bool>? = nil, onComment: (() -> Void)? = nil) {
        self.init(question, isLiked: isLiked, answer: { ExpandableText(answer) }, onComment: onComment)
    }
}

#Preview("Answer card") {
    ThemesPreview {
        AnswerCard(
            Text(verbatim: "The way to win me over"),
            answer: Text(verbatim: "Cook me dinner, then let me choose the film. I'll do the dishes."),
            isLiked: .constant(true)
        ) {}
        AnswerCard(Text(verbatim: "A song that describes me"), isLiked: .constant(false)) {
            Text(verbatim: "Anything with a long guitar solo")
                .textRole(.body)
        }
    }
    .frame(width: 360)
}
