import SwiftUI

/// How a review composer reads and writes the parts of a draft, and what it writes: pure value code, which its events
/// write.
enum ReviewComposerLook {
    /// What's typed in `part` of `draft`; nil for a part that isn't typed, the rating and the photos.
    static func text(of part: ReviewDraft.Part, in draft: ReviewDraft) -> String? {
        switch part {
        case .title: draft.title
        case .text: draft.text
        case .rating, .photos: nil
        }
    }

    /// `draft` with `text` typed in `part`; unchanged for a part that isn't typed.
    static func setting(_ part: ReviewDraft.Part, to text: String, in draft: ReviewDraft) -> ReviewDraft {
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
    static func binding(for part: ReviewDraft.Part, in draft: Binding<ReviewDraft>) -> Binding<String> {
        Binding {
            text(of: part, in: draft.wrappedValue) ?? ""
        } set: { text in
            draft.wrappedValue = setting(part, to: text, in: draft.wrappedValue)
        }
    }

    /// The part edited as the rating went from `old` to `new`: the rating, where it changed.
    static func editedPart(ratingFrom old: Int, to new: Int) -> ReviewDraft.Part? {
        old == new ? nil : .rating
    }

    /// The kit's name for `part` in the log, such as "rating": never the app's words. Each is spelled out, one a case,
    /// so renaming a case never changes what the log says.
    static func logName(of part: ReviewDraft.Part) -> String {
        switch part {
        case .rating: "rating"
        case .title: "title"
        case .text: "text"
        case .photos: "photos"
        }
    }
}

/// What a review composer writes to the log, through ``FormPartEvents``, under "ui.review-composer": that it shows,
/// each part in error and each part edited. Never the rating's words, the title, the review's words or a photo.
enum ReviewComposerEvents {
    /// The category its entries carry.
    static let category = "ui.review-composer"
}
