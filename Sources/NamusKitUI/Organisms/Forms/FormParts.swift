import NamusKitCore
import SwiftUI

/// One part a form organism of the app's parts asks for, such as an address form's city: which part it is, and what's
/// wrong with it.
protocol FormPartField {
    /// The kit's names for the form's parts, such as ``PostalAddress/Part``.
    associatedtype Part: Hashable
    /// The part it edits.
    var part: Part { get }
    /// What's wrong with what's there; nil while it's fine.
    var error: ValidationMessage? { get }
}

/// What a form organism of the app's parts, such as an address form, works out about its parts as they change:
/// pure value code, which its events write.
enum FormParts {
    /// The parts whose problem is new in `new`, in the form's `order`: each part whose reason appeared or changed since
    /// `old`; or, on the first look, when the two are the same, every part with a problem.
    static func newProblems<Part: Hashable>(
        from old: [Part: ValidationMessage.Reason],
        to new: [Part: ValidationMessage.Reason],
        in order: [Part]
    ) -> [Part] {
        order.filter { part in
            guard let reason = new[part] else { return false }
            return old == new || old[part] != reason
        }
    }

    /// `fields` with each part once, where it first comes, so no two inputs share an identity or a focus.
    static func unique<Field: FormPartField>(_ fields: [Field]) -> [Field] {
        var seen = Set<Field.Part>()
        return fields.filter { seen.insert($0.part).inserted }
    }

    /// Each field's problem, by its part: the reasons the log may write, never the words. A part given twice keeps its
    /// first.
    static func problems<Field: FormPartField>(of fields: [Field]) -> [Field.Part: ValidationMessage.Reason] {
        Dictionary(fields.compactMap { field in field.error.map { (field.part, $0.reason) } }) { first, _ in first }
    }

    /// The part among `parts` whose focus value, by `focusValue`, is `focus`: nil for no focus, or the focus of a
    /// field outside this form, such as the other address in a checkout.
    static func part<Part, Focus: Hashable>(
        focusedAt focus: Focus?,
        in parts: [Part],
        focusValue: (Part) -> Focus
    ) -> Part? {
        focus.flatMap { focus in parts.first { focusValue($0) == focus } }
    }
}

/// The parts of a form organism, such as an address form, one under another in the app's order, each known by its
/// focus value so a ``FormTemplate`` moves to it and scrolls to it, and what the form writes of them under its own
/// category: that it shows, with how many parts; each part in error as its problem appears; and each typed part
/// edited once the focus leaves it changed.
///
/// The one place the form organisms wire their parts to the template and the log, so each declares only how a part is
/// drawn, read and named.
struct FormPartStack<Field: FormPartField, Focus: Hashable, Content: View>: View {
    /// The parts, each once, in order.
    let fields: [Field]
    /// The form's focus: the template's.
    let focus: FocusState<Focus?>.Binding
    /// Each part's value in the form's focus.
    let focusValue: (Field.Part) -> Focus
    /// What's typed in a part now; nil for a part that's chosen, not typed.
    let text: (Field.Part) -> String?
    /// The kit's name for a part in the log, never the app's words.
    let logName: (Field.Part) -> String
    /// The form's category in the log, such as "ui.address-form".
    let category: String
    /// A part, drawn.
    @ViewBuilder let content: (Field) -> Content

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var edits = FormEdits<Field.Part>()

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.medium) {
            ForEach(fields, id: \.part) { field in
                content(field)
                    .id(focusValue(field.part))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            events.shown(partCount: fields.count)
        }
        .onChange(of: FormParts.problems(of: fields), initial: true) { old, new in
            for part in FormParts.newProblems(from: old, to: new, in: fields.map(\.part)) {
                if let reason = new[part] {
                    events.validationFailed(part: logName(part), reason: reason)
                }
            }
        }
        .onChange(of: focus.wrappedValue) { _, focused in
            let part = FormParts.part(focusedAt: focused, in: fields.map(\.part), focusValue: focusValue)
            if let edited = edits.focusMoved(to: part, text: text) {
                events.edited(part: logName(edited))
            }
        }
    }

    /// What the form writes, under its own category.
    private var events: FormPartEvents {
        FormPartEvents(log: log, category: category)
    }
}

/// When a typed part of a form counts as edited: as the focus leaves it changed since the focus came to it, so typing
/// counts once, as it settles, never letter by letter.
struct FormEdits<Part: Hashable> {
    private var start: (part: Part, text: String)?

    /// The focus moved to `part`, or left the form for nil: the part it left, where what's typed there, as `text`
    /// reads it, changed since the focus came. A part `text` reads nothing of isn't typed in, and counts never.
    mutating func focusMoved(to part: Part?, text: (Part) -> String?) -> Part? {
        let edited = start.flatMap { start in text(start.part) == start.text ? nil : start.part }
        start = part.flatMap { part in text(part).map { (part, $0) } }
        return edited
    }
}

/// What a form organism of the app's parts writes to the log, under its own category: that it shows, with how many
/// parts; each part in error, by its part and the reason; each part edited. A part is written by the kit's name for
/// it, never the app's words, what was typed or chosen, or the error's words.
struct FormPartEvents {
    private let log: Log

    /// Events written to `log`, under `category`: the form organism's own, such as the address form's.
    init(log: Log, category: String) {
        self.log = log.component(category)
    }

    /// The form showed, with `partCount` parts.
    func shown(partCount: Int) {
        log.notice("shown parts=\(partCount)")
    }

    /// The part the kit calls `part` showed a problem, for `reason`.
    func validationFailed(part: String, reason: ValidationMessage.Reason) {
        log.warning("validationFailed part=\(public: part) reason=\(name: reason)")
    }

    /// The part the kit calls `part` was changed.
    func edited(part: String) {
        log.debug("edited part=\(public: part)")
    }
}
