import SwiftUI

/// One part a ``ReviewComposer`` asks for, with its label in the app's words, whether it must be filled in and what's
/// wrong with it.
///
/// One type serves every review composer, whatever its focus, so one list of fields, the app's words and required
/// marks, serves a composer of the review's parts and a review inside a larger form alike. In a review composer it's
/// also `ReviewComposer.Field`, as in `ReviewComposer(draft: $draft, fields: [.title(Text("Title"))], focus: $focus)`.
///
/// ```swift
/// let reviewFields: [ReviewComposerField] = [
///     .rating(Text("Overall rating"), isRequired: true),
///     .text(Text("Your review"), limit: 2_000)
/// ]
/// ```
///
/// It holds the app's ``ValidationMessage`` and its actions for photos, so it isn't `Sendable`: make the fields where
/// the composer is drawn, on the main actor.
public struct ReviewComposerField {
    /// The part of the review it edits.
    public let part: ReviewDraft.Part
    /// What the part is, in the app's words, above it.
    let label: Text
    /// Whether the part must be filled in: its label is marked.
    let isRequired: Bool
    /// What's wrong with what's there, under it; nil while it's fine.
    let error: ValidationMessage?
    /// How it's filled in.
    let input: ReviewComposerInput

    /// The rating, as stars people tap or drag across.
    ///
    /// - Parameters:
    ///   - label: What's rated, such as "Overall rating": drawn above the stars, and the name VoiceOver reads and
    ///     Voice Control answers to.
    ///   - labels: The app's word for each rating, from one star up, shown under the stars; none by default.
    ///   - maximum: How many stars there are; 5 by default.
    ///   - isRequired: Whether a rating must be given: its label is marked; false by default.
    ///   - error: What's wrong with the rating, such as none given; nil while it's fine.
    public static func rating(
        _ label: Text,
        labels: [Text] = [],
        maximum: Int = 5,
        isRequired: Bool = false,
        error: ValidationMessage? = nil
    ) -> ReviewComposerField {
        ReviewComposerField(
            part: .rating,
            label: label,
            isRequired: isRequired,
            error: error,
            input: .rating(labels: labels, maximum: maximum)
        )
    }

    /// A line that sums the review up, typed.
    ///
    /// - Parameters:
    ///   - label: What the part is, such as "Title".
    ///   - prompt: An example shown while it's empty; none by default.
    ///   - limit: The most characters it takes, shown as a counter; none by default.
    ///   - isRequired: Whether it must be filled in; false by default.
    ///   - error: What's wrong with it; nil while it's fine.
    public static func title(
        _ label: Text,
        prompt: Text? = nil,
        limit: Int? = nil,
        isRequired: Bool = false,
        error: ValidationMessage? = nil
    ) -> ReviewComposerField {
        ReviewComposerField(
            part: .title,
            label: label,
            isRequired: isRequired,
            error: error,
            input: .typed(axis: .horizontal, prompt: prompt, help: nil, limit: limit)
        )
    }

    /// The review in the person's own words, typed over as many lines as they write.
    ///
    /// - Parameters:
    ///   - label: What the part is, such as "Your review".
    ///   - prompt: An example shown while it's empty; none by default.
    ///   - help: How to write it, under it while there's no error; none by default.
    ///   - limit: The most characters it takes, shown as a counter; none by default.
    ///   - isRequired: Whether it must be filled in; false by default.
    ///   - error: What's wrong with it; nil while it's fine.
    public static func text(
        _ label: Text,
        prompt: Text? = nil,
        help: Text? = nil,
        limit: Int? = nil,
        isRequired: Bool = false,
        error: ValidationMessage? = nil
    ) -> ReviewComposerField {
        ReviewComposerField(
            part: .text,
            label: label,
            isRequired: isRequired,
            error: error,
            input: .typed(axis: .vertical, prompt: prompt, help: help, limit: limit)
        )
    }

    /// The person's photos, in slots they add to, put in order and remove.
    ///
    /// - Parameters:
    ///   - label: What the part is, such as "Photos".
    ///   - maximum: The most photos there may be.
    ///   - error: What's wrong with the photos; nil while they're fine.
    ///   - onAdd: What the slot that adds does, such as showing the photo picker; the app adds what's chosen.
    ///   - onRetry: What trying a photo's upload again does, given the photo's identifier.
    public static func photos(
        _ label: Text,
        maximum: Int,
        error: ValidationMessage? = nil,
        onAdd: @escaping () -> Void,
        onRetry: @escaping (PhotoSlotGrid.Photo.ID) -> Void
    ) -> ReviewComposerField {
        ReviewComposerField(
            part: .photos,
            label: label,
            isRequired: false,
            error: error,
            input: .photos(maximum: maximum, onAdd: onAdd, onRetry: onRetry)
        )
    }
}

extension ReviewComposerField: FormPartField {}
