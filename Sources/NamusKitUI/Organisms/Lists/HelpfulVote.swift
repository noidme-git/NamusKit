import SwiftUI

/// What a row says and counts of the people something helped, such as a review or an answer: its words, and the count
/// it shows. Pure value code.
///
/// Internal: ``ReviewRow`` and ``QuestionAnswerRow`` share it, with ``HelpfulCountLine`` and ``HelpfulChip``, so both
/// say, count and offer Helpful one way.
enum HelpfulLook {
    /// "Helpful": the chip a person turns on when a review or an answer helped them.
    static var words: LocalizedStringResource {
        LocalizedStringResource(
            "Helpful",
            bundle: #bundle,
            comment: """
                A chip under a review, or under an answer to a question about a product, that the person turns on \
                when it helped them, which counts them among the people it helped, and turns off again.
                """
        )
    }

    /// "12 people found this helpful": how many people something helped, in the form the count needs.
    static func countWords(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) people found this helpful",
            bundle: #bundle,
            comment: """
                Under a review, or an answer to a question about a product: how many people said it helped them, the \
                person reading among them once they have, such as 12 people found this helpful.
                """
        )
    }

    /// How many people it helped, as a row shows it: the `others` the app counted, leaving the person reading out,
    /// never fewer than none, and the person reading while their Helpful is on.
    static func count(others: Int, isHelpful: Bool) -> Int {
        max(others, 0) + (isHelpful ? 1 : 0)
    }
}

/// The line that says how many people something helped, "12 people found this helpful", in the secondary role,
/// wrapping where it doesn't fit; nothing while it helped no one.
struct HelpfulCountLine: View {
    /// How many it helped, as ``HelpfulLook/count(others:isHelpful:)`` gives it.
    let count: Int

    var body: some View {
        if count > 0 {
            Text(HelpfulLook.countWords(count))
                .textRole(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The "Helpful" chip: a toggle in the chip style, on while the person reading found it helpful. VoiceOver reads it
/// as a toggle, by its words and whether it's on.
struct HelpfulChip: View {
    /// Whether the person reading found it helpful, written by the row that owns the chip as it changes.
    let isOn: Binding<Bool>

    var body: some View {
        Toggle(isOn: isOn) {
            Text(HelpfulLook.words)
        }
        .toggleStyle(.chip)
    }
}
