import SwiftUI

// The one owner of what a template says about fields in error, and how it takes people there: the summary at the top
// of a form people tried to save, or of a step of a task they tried to go on from, its lines and words, and the focus
// it moves. Used by FormTemplate and StepFlowTemplate.

/// A field in error, its name, and what's wrong with it, in the app's words: a line of a ``FormTemplate``'s or a
/// ``StepFlowTemplate``'s summary of what to fix, which says the name, then the message, as in "Email: Enter an email
/// address like name@example.com", and takes people to the field.
///
/// The name lets people and VoiceOver tell the lines apart, since a field's own message, such as "Required", often
/// doesn't name it. Give the name people see on the field, such as its label. The template never writes it to the
/// log.
///
/// It holds a ``ValidationMessage``, which isn't `Sendable`: make problems where the template is drawn, on the main
/// actor.
public struct FormProblem<Field: Hashable> {
    /// The field in error.
    public let field: Field

    /// The field's name as people see it, such as its label.
    public let name: Text

    /// What's wrong with the field and how to put it right.
    public let message: ValidationMessage

    /// A problem with `field`, called `name`, as `message` says.
    ///
    /// - Parameters:
    ///   - field: The field in error.
    ///   - name: The field's name as people see it, such as its label: "Email".
    ///   - message: What's wrong with the field and how to put it right, such as the message shown under it.
    public init(_ field: Field, name: Text, _ message: ValidationMessage) {
        self.field = field
        self.name = name
        self.message = message
    }
}

extension View {
    /// Marks this view as `field` of a ``FormTemplate``'s or a ``StepFlowTemplate``'s: it has the keyboard's focus
    /// while `focus` is `field`, and the template scrolls to it when it moves the focus there.
    ///
    /// ```swift
    /// FormField("Email", text: $email)
    ///     .formField(ProfileField.email, focus: $focus)
    /// ```
    ///
    /// - Parameters:
    ///   - field: Which of the template's fields this is.
    ///   - focus: The template's focus, the same the template was given.
    ///
    /// - Made of: SwiftUI's `focused(_:equals:)` and `id(_:)`.
    /// - Used by: an app's fields in a ``FormTemplate`` or a ``StepFlowTemplate``'s step, such as ``FormField``s and
    ///   pickers.
    public func formField<Field: Hashable>(_ field: Field, focus: FocusState<Field?>.Binding) -> some View {
        focused(focus, equals: field)
            .id(field)
    }

    /// After each refusal counted in `refusals`, moves VoiceOver to the summary's heading, through `isFocused`. It asks
    /// in the update that drew the summary, so VoiceOver has it to move to. Without VoiceOver it does nothing.
    func focusesProblemSummary(after refusals: Int, _ isFocused: AccessibilityFocusState<Bool>.Binding) -> some View {
        modifier(ProblemSummaryFocus(refusals: refusals, isFocused: isFocused))
    }
}

/// Whether people tried to save, or to go on, with fields in error, and how often.
struct TemplateProblemTries: Hashable, Sendable {
    /// Whether people tried since the template opened, last saved or moved to another step: the summary shows while
    /// fields are in error.
    var hasTried = false
    /// How many tries were refused for fields in error: a trigger only, after each of which VoiceOver moves to the
    /// summary.
    var refusals = 0

    /// A try refused for fields in error: the summary shows, and VoiceOver moves to it.
    mutating func refuse() {
        hasTried = true
        refusals += 1
    }

    /// Saved, or on another step: the summary waits for a new try. The refusals keep counting, so the next one is
    /// still a change.
    mutating func clear() {
        hasTried = false
    }
}

/// The summary of what to fix: how many fields are in error, as a heading, then a line for each, its name and its
/// first problem, one button that takes people to the field, on a card with a danger edge.
struct TemplateProblemSummary<Field: Hashable>: View {
    let problems: [FormProblem<Field>]
    let isFocused: AccessibilityFocusState<Bool>.Binding
    /// Takes people to a field: its focus, scrolled into view.
    let show: @MainActor (Field) -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            Label {
                Text(TemplateProblemsLook.headingWords(TemplateProblemsLook.fieldCount(of: problems)))
            } icon: {
                Icon(systemImage: "exclamationmark.triangle.fill", coloring: .danger)
            }
            .textRole(.danger)
            .viewAccessibility(TemplateProblemsLook.heading)
            .accessibilityFocused(isFocused)
            ForEach(TemplateProblemsLook.lines(problems), id: \.field) { problem in
                Button {
                    show(problem.field)
                } label: {
                    TemplateProblemsLook.lineWords(problem)
                }
                .buttonStyle(TextButtonStyle(tone: .danger))
            }
        }
        .padding(theme.spacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(.card, isInvalid: true)
    }
}

/// Moves VoiceOver to the summary after each refused try: what `focusesProblemSummary(after:_:)` adds.
private struct ProblemSummaryFocus: ViewModifier {
    let refusals: Int
    let isFocused: AccessibilityFocusState<Bool>.Binding

    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn

    func body(content: Content) -> some View {
        content.onChange(of: refusals) {
            // Asked once the summary is drawn, in the update that showed it, so VoiceOver has it to move to.
            if isVoiceOverOn {
                isFocused.wrappedValue = true
            }
        }
    }
}

/// The summary's rules: when it shows, its lines and how many fields they're about, the field a refused try takes
/// people to, and its words.
enum TemplateProblemsLook {
    /// The summary's heading: a heading, so VoiceOver can move straight to it.
    static let heading = ViewAccessibility(traits: .isHeader)

    /// The summary's lines: one for each field in error, with its first problem, in the order of `problems`. Each
    /// line is known by its field, so a line keeps its place, and VoiceOver's focus on it, as other fields are fixed.
    static func lines<Field: Hashable>(_ problems: [FormProblem<Field>]) -> [FormProblem<Field>] {
        var listed = Set<Field>()
        return problems.filter { listed.insert($0.field).inserted }
    }

    /// How many fields `problems` are about, which the summary's heading counts: a field with two problems counts
    /// once.
    static func fieldCount<Field: Hashable>(of problems: [FormProblem<Field>]) -> Int {
        lines(problems).count
    }

    /// The field a refused try takes people to: the first in error, in the summary's order; nil with none.
    static func firstField<Field: Hashable>(of problems: [FormProblem<Field>]) -> Field? {
        lines(problems).first?.field
    }

    /// Whether the summary shows: once people tried, as `tries` has it, while `fieldCount` fields are in error.
    static func shows(_ tries: TemplateProblemTries, fieldCount: Int) -> Bool {
        tries.hasTried && fieldCount > 0
    }

    /// Takes people to `field`: gives it the keyboard's focus, through `focus`, and scrolls it into view through
    /// `reader`, in `animation`.
    @MainActor
    static func show<Field: Hashable>(
        _ field: Field,
        focus: FocusState<Field?>.Binding,
        in reader: ScrollViewProxy,
        animation: Animation
    ) {
        focus.wrappedValue = field
        withAnimation(animation) {
            reader.scrollTo(field)
        }
    }

    /// "Email: Enter an email address like name@example.com": a line of the summary, the field's name, then what's
    /// wrong with it, so people and VoiceOver can tell the lines apart where the app's messages don't name their
    /// fields. Keyed to the form, which said it first, so a language can take its own punctuation.
    static func lineWords<Field: Hashable>(_ problem: FormProblem<Field>) -> Text {
        Text(
            "form-template.problem \(problem.name) \(problem.message.text)",
            bundle: #bundle,
            comment: """
                A line of the list at the top of a form people tried to save, or of a step of a task they tried to \
                go on from, of what they still need to fix: the field's name, then what's wrong with it, such as \
                Email: Enter an email address like name@example.com.
                """
        )
    }

    /// "1 field to fix", "5 fields to fix": the summary's heading, for `count` fields in error. Keyed to the form,
    /// which said it first.
    static func headingWords(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "form-template.problems \(count)",
            bundle: #bundle,
            comment: """
                The heading of a list at the top of a form people tried to save, or of a step of a task they tried \
                to go on from, of the fields they still need to fix: how many there are, such as 2 fields to fix.
                """
        )
    }
}
