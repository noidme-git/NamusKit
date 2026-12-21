import NamusKitCore
import SwiftUI

/// How an answer's card reads to VoiceOver, the words and symbols of its controls, and what its heart and Comment do.
enum AnswerCardLook {
    /// "Comment": the button beside the heart that starts a comment on the answer. Keyed, since the English is also a
    /// noun.
    static var commentWords: LocalizedStringResource {
        LocalizedStringResource(
            "answer-card.comment",
            defaultValue: "Comment",
            bundle: #bundle,
            comment: """
                The name of a button on a person's answer to a question on their profile, beside the heart that likes \
                the answer: starts writing a comment on it, sent with a like. A verb, not a noun.
                """
        )
    }

    /// The symbol of Comment: a speech bubble with words in it, which names no side.
    static let commentSymbol = "text.bubble"

    /// The symbol of the heart, in its outline form; the toggle fills it while the answer is liked.
    static let likeSymbol = "heart"

    /// The tone of the heart while the answer is liked: the tokens', or the accent.
    static func likeTone(in theme: ResolvedTheme) -> Tone {
        theme.components.answerCard.likeTone ?? .accent
    }

    /// What VoiceOver hears of the question: its words, as a heading, so the headings rotor moves from one answer to
    /// the next.
    static func questionAccessibility(_ question: Text) -> ViewAccessibility {
        .reading(.given(question), traits: .isHeader)
    }

    /// The card, a group whose parts keep their own elements: the question, the answer, which may be a control of the
    /// app's, such as a voice clip's player, the heart and Comment.
    static let cardAccessibility = ViewAccessibility(element: .container)

    /// `isLiked`, as the heart changes it: each change a person makes is written to `events` before the app's binding
    /// takes it.
    static func liked(_ isLiked: Binding<Bool>, events: AnswerCardEvents) -> Binding<Bool> {
        Binding {
            isLiked.wrappedValue
        } set: { isOn in
            events.likeToggled(isOn: isOn)
            isLiked.wrappedValue = isOn
        }
    }

    /// What a tap on Comment does: writes it, then runs the app's `onComment`.
    static func comment(events: AnswerCardEvents, onComment: () -> Void) {
        events.commentTapped()
        onComment()
    }
}

/// What an answer's card writes to the log, under "ui.answer-card": a like given or taken back, and a tap on Comment.
/// Never the question or the answer.
struct AnswerCardEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.answer-card"

    /// Events written to `log`, under the card's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person liked the answer, or took the like back.
    func likeToggled(isOn: Bool) {
        log.info("likeToggled isOn=\(isOn)")
    }

    /// A person tapped Comment.
    func commentTapped() {
        log.info("commentTapped")
    }
}
