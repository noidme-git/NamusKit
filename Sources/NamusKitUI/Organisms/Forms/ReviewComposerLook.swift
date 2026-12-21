import SwiftUI

/// How a review composer reads and writes the parts of a draft, and what it writes: pure value code, which its events
/// write.
enum ReviewComposerLook {
    /// `fields` with each part once, where it first comes.
    static func unique(_ fields: [ReviewComposer.Field]) -> [ReviewComposer.Field] {
        FormParts.unique(fields, by: \.part)
    }

    /// What's typed in `part` of `draft`; nil for a part that isn't typed, the rating and the photos.
    static func text(of part: ReviewComposer.Part, in draft: ReviewDraft) -> String? {
        switch part {
        case .title: draft.title
        case .text: draft.text
        case .rating, .photos: nil
        }
    }

    /// `draft` with `text` typed in `part`; unchanged for a part that isn't typed.
    static func setting(_ part: ReviewComposer.Part, to text: String, in draft: ReviewDraft) -> ReviewDraft {
        var draft = draft
        switch part {
        case .title: draft.title = text
        case .text: draft.text = text
        case .rating, .photos: break
        }
        return draft
    }

    /// What's typed in `part` of the draft `draft` holds, as a binding that writes it back.
    @MainActor
    static func binding(for part: ReviewComposer.Part, in draft: Binding<ReviewDraft>) -> Binding<String> {
        Binding {
            text(of: part, in: draft.wrappedValue) ?? ""
        } set: { text in
            draft.wrappedValue = setting(part, to: text, in: draft.wrappedValue)
        }
    }

    /// The part edited as the rating went from `old` to `new`: the rating, where it changed.
    static func editedPart(ratingFrom old: Int, to new: Int) -> ReviewComposer.Part? {
        old == new ? nil : .rating
    }

    /// Each field's problem, by its part: the reasons the log may write, never the words.
    static func problems(of fields: [ReviewComposer.Field]) -> [ReviewComposer.Part: ValidationMessage.Reason] {
        Dictionary(fields.compactMap { field in field.error.map { (field.part, $0.reason) } }) { first, _ in first }
    }

    /// The kit's name for `part` in the log, such as "rating": never the app's words.
    static func logName(of part: ReviewComposer.Part) -> String {
        String(describing: part)
    }
}

/// What a review composer writes to the log, through ``FormPartEvents``, under "ui.review-composer": that it shows,
/// each part in error and each part edited. Never the rating's words, the title, the review's words or a photo.
enum ReviewComposerEvents {
    /// The category its entries carry.
    static let category = "ui.review-composer"
}
