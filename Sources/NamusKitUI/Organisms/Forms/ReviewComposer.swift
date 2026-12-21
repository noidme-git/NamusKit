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
/// @FocusState private var focus: ReviewComposer.Part?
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
/// VoiceOver reads the rating as one adjustable element named by its label, with the app's word after the rating;
/// the title and the words by their labels, with "required" after them where they are and their errors as hints; the
/// photos as a group named by its label. An error that appears is read out, as a form field's is. Everything wraps and
/// stacks at the accessibility text sizes and starts from the leading edge, so it mirrors in right-to-left languages.
///
/// It writes to the log under "ui.review-composer": at notice when it shows, with how many parts; at warning each part
/// that shows a problem, by the part and the reason, as it appears; at debug each part edited, the title and words once
/// the focus leaves them changed, the rating as it changes. Never the rating's words, the title, the review's words or
/// a photo. Its parts write their own: the rating each star given, the photos each one added, moved or removed.
///
/// Don't use it to show a review: that's a ``ReviewRow``. Don't post in it: the form template's save does.
///
/// - Made of: a ``RatingPicker`` and a ``PhotoSlotGrid``, each with a form field's label and error, and a ``FormField``
///   for the title and for the words.
/// - Used by: an app's write-a-review forms, for a product, a seller, a stay or a service.
public struct ReviewComposer: View {
    /// A part of a review the composer edits: what the form's focus moves between and scrolls to.
    public enum Part: Sendable, Hashable, CaseIterable {
        /// The rating.
        case rating
        /// A line that sums the review up.
        case title
        /// The review in the person's own words.
        case text
        /// The person's photos.
        case photos
    }

    /// One part the composer asks for, with its label in the app's words, whether it must be filled in and what's
    /// wrong with it.
    ///
    /// It holds the app's ``ValidationMessage`` and its actions for photos, so it isn't `Sendable`: make the fields
    /// where the composer is drawn, on the main actor.
    public struct Field {
        /// The part of the review it edits.
        public let part: Part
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
    private let focus: FocusState<Part?>.Binding

    /// Creates a review composer.
    ///
    /// - Parameters:
    ///   - draft: The review it edits, part by part.
    ///   - fields: The parts it asks for, in order, each in the app's words. A part listed twice is drawn once.
    ///   - focus: Which part has the keyboard's focus: the form's, the same a ``FormTemplate`` is given.
    public init(draft: Binding<ReviewDraft>, fields: [Field], focus: FocusState<Part?>.Binding) {
        _draft = draft
        self.fields = ReviewComposerLook.unique(fields)
        self.focus = focus
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var edits = FormEdits<Part>()

    /// The composer's parts.
    public var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.medium) {
            ForEach(fields, id: \.part) { field in
                ReviewComposerPart(field: field, draft: $draft, focus: focus)
                    .id(field.part)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            events.shown(partCount: fields.count)
        }
        .onChange(of: ReviewComposerLook.problems(of: fields), initial: true) { old, new in
            for part in FormParts.newProblems(from: old, to: new, in: fields.map(\.part)) {
                if let reason = new[part] {
                    events.validationFailed(part: ReviewComposerLook.logName(of: part), reason: reason)
                }
            }
        }
        .onChange(of: focus.wrappedValue) { _, part in
            let edited = edits.focusMoved(to: part) { ReviewComposerLook.text(of: $0, in: draft) }
            if let edited {
                events.edited(part: ReviewComposerLook.logName(of: edited))
            }
        }
        .onChange(of: draft.rating) { old, new in
            if let edited = ReviewComposerLook.editedPart(ratingFrom: old, to: new) {
                events.edited(part: ReviewComposerLook.logName(of: edited))
            }
        }
    }

    /// What the composer writes, under its own category.
    private var events: FormPartEvents {
        FormPartEvents(log: log, category: ReviewComposerEvents.category)
    }
}

/// How one part of a review is filled in.
enum ReviewComposerInput {
    /// Stars, out of `maximum`, with the app's word for each rating.
    case rating(labels: [Text], maximum: Int)
    /// Typed along `axis`, with the app's prompt, help and limit where it gives them.
    case typed(axis: Axis, prompt: Text?, help: Text?, limit: Int?)
    /// Photos in slots, up to `maximum`, added and tried again through the app.
    case photos(maximum: Int, onAdd: () -> Void, onRetry: (PhotoSlotGrid.Photo.ID) -> Void)
}

/// One part of a review composer, drawn as its input asks, marked for the form's focus where people type in it.
private struct ReviewComposerPart: View {
    let field: ReviewComposer.Field
    @Binding var draft: ReviewDraft
    let focus: FocusState<ReviewComposer.Part?>.Binding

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
            .focused(focus, equals: field.part)
        case .photos(let maximum, let onAdd, let onRetry):
            LabelledInput(label: field.label, isRequired: field.isRequired, error: field.error, naming: .asGroup) {
                PhotoSlotGrid($draft.photos, maximum: maximum, marksMain: false, onAdd: onAdd, onRetry: onRetry)
            }
        }
    }
}

#Preview("Review composer") {
    @Previewable @State var draft = ReviewDraft(rating: 4, title: "Fits well")
    @Previewable @FocusState var focus: ReviewComposer.Part?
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
