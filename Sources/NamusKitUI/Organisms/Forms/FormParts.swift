import NamusKitCore
import SwiftUI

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

    /// The fields among `fields` whose parts come first, in order: a part given twice is kept where it first comes, so
    /// no two inputs share an identity or a focus.
    static func unique<Field, Part: Hashable>(_ fields: [Field], by part: (Field) -> Part) -> [Field] {
        var seen = Set<Part>()
        return fields.filter { seen.insert(part($0)).inserted }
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
