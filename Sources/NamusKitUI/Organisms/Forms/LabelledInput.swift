import SwiftUI

/// An input a form organism draws that isn't typed in, such as a picker, a rating or a group of photos, laid out as a
/// ``FormField`` is: its label above it, with a mark where it must be filled in, then the input, then its error, which
/// VoiceOver hears as it appears, as a form field's is.
///
/// The label above is drawn only. The input carries the name itself, `byInput`, as a picker reads its label and a
/// rating its title, or is read as a group the label names, `asGroup`, as a phone number's code and number are, so
/// VoiceOver never reads the label twice.
///
/// - Made of: a form field's label and footer, around the input.
/// - Used by: ``AddressForm``'s phone number and region, ``ReviewComposer``'s rating and photos, and ``BidPanel``'s
///   amount.
struct LabelledInput<Input: View>: View {
    /// How VoiceOver finds the input's name.
    enum Naming {
        /// The input reads the label itself, as a picker or a rating does.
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
            switch naming {
            case .byInput:
                input
            case .asGroup:
                input
                    .viewAccessibility(LabelledInputLook.groupAccessibility(label: label, isRequired: isRequired))
            }
            FormFieldFooter(
                help: nil,
                error: error,
                count: 0,
                limit: nil,
                helpRole: tokens.resolvedHelpTextRole,
                isReadingError: $isReadingError
            )
        }
        .onChange(of: error?.reason) { previous, reason in
            guard let error, FormFieldLook.announces(from: previous, to: reason) else { return }
            FormFieldLook.announce(error, locale: locale, announcer: announcer) {
                isReadingError = true
            }
        }
    }
}

/// What VoiceOver hears of an input laid out as a form field is: pure value code.
enum LabelledInputLook {
    /// What VoiceOver hears of an input read as a group: a container named by `label`, with "required" after it where
    /// the input must be filled in, whose parts keep their own words.
    static func groupAccessibility(label: Text, isRequired: Bool) -> ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.given(name(label, isRequired: isRequired))))
    }

    /// `label` as VoiceOver reads it: "Mobile number, required" where the input must be filled in.
    static func name(_ label: Text, isRequired: Bool) -> Text {
        isRequired ? FormFieldLook.required(label) : label
    }
}
