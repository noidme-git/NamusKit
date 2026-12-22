import SwiftUI

/// An input a form organism draws that isn't typed in, such as a picker, a rating or a group of photos, laid out as a
/// ``FormField`` is: its label above it, with a mark where it must be filled in, then the input, then its error, which
/// VoiceOver hears as it appears or changes, as a form field's is.
///
/// The label above is drawn only: what VoiceOver hears of the input is this view's one job, as a form field's is. The
/// input is named by the label, `byInput`, as a picker, a rating or an amount is: the label, with "required" after it
/// where it is, its error as the hint, and its value its own. Or it's read as a group the label names, `asGroup`, as a
/// phone number's code and number are, with the error as the group's hint. Either way VoiceOver never reads the label
/// twice, and every input laid out this way reads "required" and its error alike.
///
/// - Made of: a form field's label and footer, around the input.
/// - Used by: ``AddressForm``'s phone number, ``ReviewComposer``'s rating and photos, and ``BidPanel``'s amount.
struct LabelledInput<Input: View>: View {
    /// How VoiceOver finds the input's name.
    enum Naming {
        /// The input is named by the label, keeping its own value, as a picker or a rating is.
        case byInput
        /// The input is read as a group named by the label, with what's inside it after.
        case asGroup
    }

    let label: Text
    let isRequired: Bool
    let error: ValidationMessage?
    let naming: Naming
    @ViewBuilder let input: Input

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @AccessibilityFocusState private var isReadingError: Bool

    var body: some View {
        let tokens = theme.components.formField
        VStack(alignment: .leading, spacing: tokens.spacing(in: theme)) {
            FormFieldLabel(label: label, isRequired: isRequired, role: tokens.resolvedLabelTextRole)
            input
                .viewAccessibility(accessibility)
            FormFieldFooter(
                help: nil,
                error: error,
                count: 0,
                limit: nil,
                helpRole: tokens.resolvedHelpTextRole,
                isReadingError: $isReadingError
            )
        }
        .onChange(of: error.map(FormFieldLook.Announced.init)) { previous, announced in
            guard let error, FormFieldLook.announces(from: previous, to: announced) else { return }
            FormFieldLook.announce(error, locale: locale, announcer: announcer) {
                isReadingError = true
            }
        }
    }

    /// What VoiceOver hears of the input, by how it's named. The naming is fixed for each input, so the kind of
    /// element never changes while it's shown.
    private var accessibility: ViewAccessibility {
        switch naming {
        case .byInput: FormFieldLook.inputAccessibility(label: label, isRequired: isRequired, error: error)
        case .asGroup: LabelledInputLook.groupAccessibility(label: label, isRequired: isRequired, error: error)
        }
    }
}

/// What VoiceOver hears of an input laid out as a form field is: pure value code.
enum LabelledInputLook {
    /// What VoiceOver hears of an input read as a group: a container named by `label`, with "required" after it where
    /// the input must be filled in, and `error` as its hint, whose parts keep their own words.
    static func groupAccessibility(label: Text, isRequired: Bool, error: ValidationMessage?) -> ViewAccessibility {
        ViewAccessibility(
            element: .container,
            label: .words(.given(name(label, isRequired: isRequired))),
            hint: error.map { .given($0.text) }
        )
    }

    /// `label` as VoiceOver reads it: "Mobile number, required" where the input must be filled in.
    static func name(_ label: Text, isRequired: Bool) -> Text {
        isRequired ? FormFieldLook.required(label) : label
    }
}
