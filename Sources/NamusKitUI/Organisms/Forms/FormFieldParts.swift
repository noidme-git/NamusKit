import SwiftUI

/// A form field's label, with its required mark: skipped by VoiceOver, which reads both with the input.
///
/// - Used by: ``FormField``, and, through ``LabelledInput``, ``AddressForm`` and ``ReviewComposer`` for their
///   inputs that aren't typed in, and ``BidPanel`` for its amount.
struct FormFieldLabel: View {
    let label: Text
    let isRequired: Bool
    let role: TextRole

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xxSmall) {
            label
                .textRole(role)
                .fixedSize(horizontal: false, vertical: true)
            if isRequired {
                Text(verbatim: FormFieldLook.requiredMark)
                    .textRole(.danger)
            }
        }
        .textMarkRoom()
        .viewAccessibility(.hidden)
    }
}

/// What's under a form field's input: its error or help, and its counter.
///
/// - Used by: ``FormField``, and, through ``LabelledInput``, ``AddressForm`` and ``ReviewComposer`` for their
///   inputs that aren't typed in, and ``BidPanel`` for its amount.
struct FormFieldFooter: View {
    let help: Text?
    let error: ValidationMessage?
    let count: Int
    let limit: Int?
    let helpRole: TextRole
    let isReadingError: AccessibilityFocusState<Bool>.Binding

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        if error != nil || help != nil || limit != nil {
            let layout = theme.sideBySideLayout(
                alignment: .firstTextBaseline,
                spacing: theme.spacing.small,
                stackedSpacing: theme.spacing.xxSmall
            )
            layout {
                Group {
                    if let error {
                        Label {
                            error.text
                        } icon: {
                            Icon(systemImage: FormFieldLook.errorSymbol)
                        }
                        .labelStyle(CaptionLabelStyle(tone: .danger))
                        .accessibilityFocused(isReadingError)
                    } else if let help {
                        help
                            .textRole(helpRole)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let limit {
                    Text(FormFieldLook.counter(count: count, limit: limit))
                        .textRole(FormFieldLook.isOverLimit(count: count, limit: limit) ? .danger : helpRole)
                        .monospacedDigit()
                        .viewAccessibility(FormFieldLook.counterAccessibility(count: count, limit: limit))
                }
            }
            .textMarkRoom()
        }
    }
}
