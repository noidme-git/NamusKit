import NamusKitCore
import SwiftUI

/// The parts of a review people write, as the app lists them, each in the app's words: the rating, with the app's word
/// for each, a title, their words, and their photos.
///
/// The app passes the draft as a binding, the parts it asks for in the order it wants them, and the focus of the form
/// around it. Put it in a ``FormTemplate``'s section, whose save posts the review: the template runs the app's post
/// once, shows a failure, sums up the problems and moves people through the fields with Return. Give the template the
/// same focus, the parts people type in, and the problems the app's checks find, as each part shows its own. The kit
/// posts nothing and checks nothing.
///
/// ```swift
/// @State private var draft = ReviewDraft()
/// @FocusState private var focus: ReviewDraft.Part?
///
/// FormTemplate(focus: $focus, fields: [.title, .text], problems: problems, hasChanges: draft != ReviewDraft()) {
///     Section {
///         ReviewComposer(draft: $draft, fields: [
///             .rating(Text("Overall rating"), labels: ratingWords, isRequired: true, error: ratingError),
///             .title(Text("Title"), limit: 60),
///             .text(Text("Your review"), help: Text("What did you like or dislike?"), limit: 2_000, isRequired: true),
///             .photos(Text("Photos"), maximum: 6) { isPickingPhoto = true } onRetry: { uploads.retry($0) }
///         ], focus: $focus)
///     }
/// } bar: { form in
///     ActionBar(primary: BarAction("Post Review") { form.save() })
/// } save: {
///     try await reviews.post(draft)
/// }
/// ```
///
/// - States: empty, rated, written, with photos; parts in error, each with its message.
/// - Interactions: rate, type the title and the words, add, order and remove photos.
///
/// The rating is a ``RatingPicker``, with the app's word for the rating under the stars where it gives them; the title
/// and the words are ``FormField``s, the words over as many lines as people write; the photos a ``PhotoSlotGrid``, with
/// no main photo. Each has its label above it, marked where it must be filled in, and its error under it. A part
/// listed twice is drawn once, where it first comes.
///
/// VoiceOver reads each part by its label, with "required" after it where it is and its error as the hint: the rating
/// as one adjustable element, with the app's word after the rating; the title and the words as their fields; the
/// photos as a group. An error that appears is read out, as a form field's is. Everything wraps and stacks at the
/// accessibility text sizes and starts from the leading edge, so it mirrors in right-to-left languages.
///
/// It writes to the log under "ui.review-composer": at notice when it shows, with how many parts; at warning each part
/// that shows a problem, by the part and the reason, as it appears; at debug each part edited, the title and words once
/// the focus leaves them changed, the rating as it changes. Never the rating's words, the title, the review's words or
/// a photo. Its parts write their own: the rating each star given, the photos each one added, moved or removed.
///
/// A form of more than the review, such as a review with the name to show beside it, keeps its own fields as the
/// template's focus and wraps the review's parts in them: `ReviewComposer(draft:fields:focus:equals:)`, given its
/// field for a part, such as `ReviewFormField.review`.
///
/// Don't use it to show a review: that's a ``ReviewRow``. Don't post in it: the form template's save does.
///
/// - Made of: a ``RatingPicker`` and a ``PhotoSlotGrid``, each with a form field's label and error, and a ``FormField``
///   for the title and for the words.
/// - Used by: an app's write-a-review forms, for a product, a seller, a stay or a service.
public struct ReviewComposer<Focus: Hashable>: View {
    /// One part the composer asks for, with its label in the app's words, whether it must be filled in and what's
    /// wrong with it.
    ///
    /// It holds the app's ``ValidationMessage`` and its actions for photos, so it isn't `Sendable`: make the fields
    /// where the composer is drawn, on the main actor.
    public struct Field {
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
        ) -> Field {
            Field(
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
        ) -> Field {
            Field(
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
        ) -> Field {
            Field(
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
        ) -> Field {
            Field(
                part: .photos,
                label: label,
                isRequired: false,
                error: error,
                input: .photos(maximum: maximum, onAdd: onAdd, onRetry: onRetry)
            )
        }
    }

    @Binding private var draft: ReviewDraft
    private let fields: [Field]
    private let focus: FocusState<Focus?>.Binding
    private let focusValue: (ReviewDraft.Part) -> Focus

    /// Creates a review composer whose parts are fields of a larger form.
    ///
    /// - Parameters:
    ///   - draft: The review it edits, part by part.
    ///   - fields: The parts it asks for, in order, each in the app's words. A part listed twice is drawn once.
    ///   - focus: Which field has the keyboard's focus: the form's, the same a ``FormTemplate`` is given.
    ///   - focusValue: Each part's field in the form's focus, such as `ReviewFormField.review`, which wraps the part.
    public init(
        draft: Binding<ReviewDraft>,
        fields: [Field],
        focus: FocusState<Focus?>.Binding,
        equals focusValue: @escaping (ReviewDraft.Part) -> Focus
    ) {
        _draft = draft
        self.fields = FormParts.unique(fields)
        self.focus = focus
        self.focusValue = focusValue
    }

    @EnvironmentLog private var log

    /// The composer's parts.
    public var body: some View {
        FormPartStack(
            fields: fields,
            focus: focus,
            focusValue: focusValue,
            text: { [draft = $draft] in ReviewComposerLook.text(of: $0, in: draft.wrappedValue) },
            logName: ReviewComposerLook.logName(of:),
            category: ReviewComposerEvents.category,
            content: { field in
                ReviewComposerPart(field: field, draft: $draft, focus: focus, focusValue: focusValue(field.part))
            }
        )
        .onChange(of: draft.rating) { old, new in
            if let edited = ReviewComposerLook.editedPart(ratingFrom: old, to: new) {
                FormPartEvents(log: log, category: ReviewComposerEvents.category)
                    .edited(part: ReviewComposerLook.logName(of: edited))
            }
        }
    }
}

extension ReviewComposer where Focus == ReviewDraft.Part {
    /// Creates a review composer whose parts are the form's fields: the form's focus is a part of the review.
    ///
    /// - Parameters:
    ///   - draft: The review it edits, part by part.
    ///   - fields: The parts it asks for, in order, each in the app's words. A part listed twice is drawn once.
    ///   - focus: Which part has the keyboard's focus: the form's, the same a ``FormTemplate`` is given.
    public init(draft: Binding<ReviewDraft>, fields: [Field], focus: FocusState<ReviewDraft.Part?>.Binding) {
        self.init(draft: draft, fields: fields, focus: focus, equals: { $0 })
    }
}

extension ReviewComposer.Field: FormPartField {}

/// How one part of a review is filled in.
enum ReviewComposerInput {
    /// Stars, out of `maximum`, with the app's word for each rating.
    case rating(labels: [Text], maximum: Int)
    /// Typed along `axis`, with the app's prompt, help and limit where it gives them.
    case typed(axis: Axis, prompt: Text?, help: Text?, limit: Int?)
    /// Photos in slots, up to `maximum`, added and tried again through the app.
    case photos(maximum: Int, onAdd: () -> Void, onRetry: (PhotoSlotGrid.Photo.ID) -> Void)
}

/// One part of a review composer, drawn as its input asks, marked for the form's focus, as `focusValue`, where people
/// type in it.
private struct ReviewComposerPart<Focus: Hashable>: View {
    let field: ReviewComposer<Focus>.Field
    @Binding var draft: ReviewDraft
    let focus: FocusState<Focus?>.Binding
    let focusValue: Focus

    var body: some View {
        switch field.input {
        case .rating(let labels, let maximum):
            LabelledInput(label: field.label, isRequired: field.isRequired, error: field.error, naming: .byInput) {
                RatingPicker(field.label, selection: $draft.rating, maximum: maximum, labels: labels)
            }
        case .typed(let axis, let prompt, let help, let limit):
            FormField(
                field.label,
                text: ReviewComposerLook.binding(for: field.part, in: $draft),
                prompt: prompt,
                help: help,
                error: field.error,
                limit: limit,
                isRequired: field.isRequired,
                axis: axis
            )
            .focused(focus, equals: focusValue)
        case .photos(let maximum, let onAdd, let onRetry):
            LabelledInput(label: field.label, isRequired: field.isRequired, error: field.error, naming: .asGroup) {
                PhotoSlotGrid($draft.photos, maximum: maximum, marksMain: false, onAdd: onAdd, onRetry: onRetry)
            }
        }
    }
}

#Preview("Review composer") {
    @Previewable @State var draft = ReviewDraft(rating: 4, title: "Fits well")
    @Previewable @FocusState var focus: ReviewDraft.Part?
    ThemesPreview {
        ReviewComposer(draft: $draft, fields: [
            .rating(Text(verbatim: "Overall rating"), labels: ["Bad", "Poor", "Fine", "Good", "Great"].map {
                Text(verbatim: $0)
            }, isRequired: true),
            .title(Text(verbatim: "Title"), limit: 60),
            .text(Text(verbatim: "Your review"), limit: 500, isRequired: true),
            .photos(Text(verbatim: "Photos"), maximum: 4, onAdd: {}, onRetry: { _ in })
        ], focus: $focus)
        .frame(width: 340)
    }
}
