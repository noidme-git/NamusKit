import NamusKitCore
import SwiftUI

/// Which of a form field's inputs holds the focus: a secure field keeps both, one shown at a time.
enum FormFieldInput: Hashable {
    /// The secure field, which hides what's typed.
    case hidden
    /// The text field, which shows what's typed.
    case shown
}

/// A form field's words and symbols, what VoiceOver hears of it, and what its button and errors do.
enum FormFieldLook {
    /// The fewest lines a field on the vertical axis shows.
    static let minimumLines = 3
    /// The mark after a required field's label.
    static let requiredMark = "*"
    /// The symbol before an error.
    static let errorSymbol = "exclamationmark.circle.fill"

    /// Whether `count` characters are more than `limit`; never without one.
    static func isOverLimit(count: Int, limit: Int?) -> Bool {
        limit.map { count > $0 } ?? false
    }

    /// What VoiceOver hears of the input: its label, then the `unit` it takes where it has one, with "required" after
    /// them where it is, "Asking price, Indian rupees, required", and the error as its hint; Voice Control answers to
    /// the label alone.
    static func inputAccessibility(
        label: Text,
        isRequired: Bool,
        error: ValidationMessage?,
        unit: Text? = nil
    ) -> ViewAccessibility {
        let name = unit.flatMap { SpokenList.joined([label, $0]) } ?? label
        return ViewAccessibility(
            label: .words(.given(isRequired ? required(name) : name)),
            hint: error.map { .given($0.text) },
            inputLabels: [.given(label)]
        )
    }

    /// What a change of a value field's typed `text` leaves, by `entry`'s rules in `locale`: written to `events` as
    /// trimmed where it dropped what the field can't take, never what or how much.
    static func typed(
        _ text: String,
        entry: NumberEntry,
        locale: Locale,
        events: FormFieldEvents
    ) -> NumberEntry.Taken {
        let taken = entry.take(text, in: locale)
        if taken.wasTrimmed {
            events.trimmed()
        }
        return taken
    }

    /// "Name, required": a required field's label as VoiceOver reads it.
    static func required(_ label: Text) -> Text {
        Text(
            "\(label), required",
            bundle: #bundle,
            comment: "How VoiceOver reads the name of a form field that must be filled in, such as Name, required."
        )
    }

    /// "12/50": the characters typed and the most the field takes.
    static func counter(count: Int, limit: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count)/\(limit)",
            bundle: #bundle,
            comment: "A counter under a text field: the characters typed, then the most it takes, such as 12/50."
        )
    }

    /// What VoiceOver hears of the counter: "38 characters left", or "2 characters over the limit".
    static func counterAccessibility(count: Int, limit: Int) -> ViewAccessibility {
        .reading(.kit(counterWords(count: count, limit: limit)))
    }

    /// "38 characters left" or "2 characters over the limit", in the language's form for the number.
    static func counterWords(count: Int, limit: Int) -> LocalizedStringResource {
        if count > limit {
            return LocalizedStringResource(
                "\(count - limit) characters over the limit",
                bundle: #bundle,
                comment: """
                    What VoiceOver reads for a text field's counter once too much is typed, such as 2 characters over \
                    the limit. The one form is for a single character.
                    """
            )
        }
        return LocalizedStringResource(
            "\(limit - count) characters left",
            bundle: #bundle,
            comment: """
                What VoiceOver reads for a text field's counter: how many more characters it takes, such as 38 \
                characters left. The one form is for a single character.
                """
        )
    }

    /// "Show password" or "Hide password": the name of the button that shows or hides what's typed.
    static func revealName(isRevealed: Bool) -> LocalizedStringResource {
        if isRevealed {
            return LocalizedStringResource(
                "Hide password",
                bundle: #bundle,
                comment: "The spoken name of the eye button in a password field that hides the password again."
            )
        }
        return LocalizedStringResource(
            "Show password",
            bundle: #bundle,
            comment: "The spoken name of the eye button in a password field that shows the password as it's typed."
        )
    }

    /// The show and hide button's symbol: an eye to show, a crossed-out eye to hide.
    static func revealSymbol(isRevealed: Bool) -> String {
        isRevealed ? "eye.slash" : "eye"
    }

    /// What the empty input shows: the app's example, or nothing, never the label, which is drawn above the input
    /// already (an input given no prompt shows its label in its place).
    static func prompt(_ prompt: Text?) -> Text {
        prompt ?? Text(verbatim: "")
    }

    /// The input that shows: the text field while what's typed is revealed (or the field isn't secure), else the
    /// secure field.
    static func input(isRevealed: Bool) -> FormFieldInput {
        isRevealed ? .shown : .hidden
    }

    /// Where the focus goes once show and hide turns to `isRevealed`: to the input now shown where an input had it
    /// (`focus`), so the person keeps typing and the keyboard stays; nowhere where none had it.
    static func focus(after focus: FormFieldInput?, isRevealed: Bool) -> FormFieldInput? {
        focus == nil ? nil : input(isRevealed: isRevealed)
    }

    /// What a tap on show or hide does: writes the state it turns to, then turns it.
    static func toggleReveal(_ isRevealed: Binding<Bool>, events: FormFieldEvents) {
        events.revealToggled(isOn: !isRevealed.wrappedValue)
        isRevealed.wrappedValue.toggle()
    }

    /// What tells an error from the last one for its announcement: its reason, and its words where the kit can read
    /// them, a string's or a resource's, as a string literal's are. A `LocalizedStringKey` or a `Text` can't be read
    /// back, and SwiftUI doesn't tell two of them with the same interpolated words alike each time, so such an error is
    /// told by its reason.
    struct Announced: Equatable {
        /// The words, where the kit can read them.
        let words: SpokenTitle?
        /// The kind of problem.
        let reason: ValidationMessage.Reason

        /// What tells `error` apart.
        init(_ error: ValidationMessage) {
            words = error.spoken
            reason = error.reason
        }
    }

    /// Whether an error told by `announced` is announced, coming after `previous`: as it appears, and as it changes,
    /// in its reason or in words the kit can read; never as the field appears with it, nor as the same error is made
    /// again on an update.
    static func announces(from previous: Announced?, to announced: Announced?) -> Bool {
        announced != nil && previous != announced
    }

    /// Announces `error`: speaks its words in `locale` through `announcer` where the kit can read them, or else runs
    /// `moveFocus`, which moves VoiceOver to them.
    @MainActor
    static func announce(
        _ error: ValidationMessage,
        locale: Locale,
        announcer: Announcer,
        moveFocus: () -> Void
    ) {
        if let words = error.spoken?.resolved(in: locale) {
            announcer.announce(words)
        } else {
            moveFocus()
        }
    }
}

/// What a form field writes to the log, under "ui.form-field": its limit, show and hide, each option chosen, and what
/// a value field drops; its focus and validity go through ``FieldEvents`` under the same category. Never what's typed,
/// its length, what's dropped, the value, the label or the error's words.
struct FormFieldEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.form-field"

    /// Events written to `log`, under the form field's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// What's typed went from over the field's limit (`wasOver`) or within it to `isOver`, or, when the two are the
    /// same, the field appeared with it: over the limit is a warning, back within it a debug entry, and a field that
    /// appears within its limit nothing.
    func limitChanged(from wasOver: Bool, to isOver: Bool) {
        if isOver {
            log.warning("overLimit")
        } else if wasOver {
            log.debug("withinLimit")
        }
    }

    /// A person tapped show or hide, turning what's typed shown (`isOn`) or hidden.
    func revealToggled(isOn: Bool) {
        log.info("revealToggled isOn=\(isOn)")
    }

    /// A person chose the option at `index`, from 0, from a menu field.
    func chosen(index: Int) {
        log.info("chosen index=\(index)")
    }

    /// A value field dropped what it can't take from what was typed, such as letters or a third digit after the point.
    func trimmed() {
        log.debug("trimmed")
    }
}
