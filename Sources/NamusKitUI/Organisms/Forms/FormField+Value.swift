import NamusKitCore
import SwiftUI

extension FormField {
    /// Creates a form field that takes a number, an amount of money or a measurement, labelled by a localized string
    /// from the app's main bundle, as `FormField("Asking price", value: $price, format: .currency(code: "INR"))`.
    public init(
        _ labelKey: LocalizedStringKey,
        value: Binding<Decimal?>,
        format: NumberFormat = .number,
        fractionDigits: Int? = nil,
        prompt: Text? = nil,
        help: Text? = nil,
        error: ValidationMessage? = nil,
        isRequired: Bool = false
    ) {
        self.init(
            Text(labelKey),
            value: value,
            format: format,
            fractionDigits: fractionDigits,
            prompt: prompt,
            help: help,
            error: error,
            isRequired: isRequired
        )
    }

    /// Creates a form field that takes a number, labelled by a localized string resource, such as one from a
    /// package's own bundle.
    @_disfavoredOverload
    public init(
        _ labelResource: LocalizedStringResource,
        value: Binding<Decimal?>,
        format: NumberFormat = .number,
        fractionDigits: Int? = nil,
        prompt: Text? = nil,
        help: Text? = nil,
        error: ValidationMessage? = nil,
        isRequired: Bool = false
    ) {
        self.init(
            Text(labelResource),
            value: value,
            format: format,
            fractionDigits: fractionDigits,
            prompt: prompt,
            help: help,
            error: error,
            isRequired: isRequired
        )
    }

    /// Creates a form field that takes a number, labelled by a string shown as it is.
    @_disfavoredOverload
    public init<Label: StringProtocol>(
        _ label: Label,
        value: Binding<Decimal?>,
        format: NumberFormat = .number,
        fractionDigits: Int? = nil,
        prompt: Text? = nil,
        help: Text? = nil,
        error: ValidationMessage? = nil,
        isRequired: Bool = false
    ) {
        self.init(
            Text(label),
            value: value,
            format: format,
            fractionDigits: fractionDigits,
            prompt: prompt,
            help: help,
            error: error,
            isRequired: isRequired
        )
    }

    /// Creates a form field that takes a number, an amount of money or a measurement, typed on the number pad,
    /// labelled by a `Text` you have formatted.
    ///
    /// In place of typed words, the input takes digits, of any script, and the locale's decimal separator where a
    /// fraction is allowed, on the number pad, or the decimal pad where a fraction is allowed; whatever else is typed
    /// or pasted is dropped. The currency's symbol, the percent sign or the unit ``NumberFormat`` gives sits beside
    /// the digits, on the side the locale writes it, in the look the ``FormFieldTokens`` give it. While the person
    /// types, the digits stay as typed, ungrouped; once they leave the field, the number is written as the locale
    /// writes it, "22,25,000", and text that holds no number, as a lone separator, goes. The value moves as the digits
    /// do, so a button that waits for an amount turns on as it's typed. The number pads have no Return key: give the
    /// form a way on, such as a toolbar's Done.
    ///
    /// VoiceOver reads the input by its label and the unit's name, "Asking price, Indian rupees", with "required"
    /// after them where it is, the number as its value and the error as its hint; Voice Control answers to the label.
    /// As the field drops what it can't take, it writes "trimmed" to the log at debug, under "ui.form-field", never
    /// what was dropped or the value.
    ///
    /// - Parameters:
    ///   - label: What the field takes, such as "Asking price", above it.
    ///   - value: The number typed; nil while the field is empty. Zero and up: the field takes no sign.
    ///   - format: What the number is (``NumberFormat``): its symbol or unit shows beside the digits, and it's
    ///     written as the locale writes it once the person leaves the field; a plain number by default.
    ///   - fractionDigits: The most digits after the decimal separator: nil, the default, for the format's own, which
    ///     is the currency's minor units for money, none for a year, and any for the rest; 0 for whole numbers.
    ///   - prompt: An example shown in the empty input, in digits alone, such as "2,000"; none by default.
    ///   - help: How to fill it in, under the input while there's no error; none by default.
    ///   - error: Why the number can't be used, such as one under the least the app takes; nil while it's fine. The
    ///     kit checks no bounds: the app does, and passes its error.
    ///   - isRequired: Whether the field must be filled in: its label is marked, and VoiceOver says "required".
    public init(
        _ label: Text,
        value: Binding<Decimal?>,
        format: NumberFormat = .number,
        fractionDigits: Int? = nil,
        prompt: Text? = nil,
        help: Text? = nil,
        error: ValidationMessage? = nil,
        isRequired: Bool = false
    ) {
        self.init(
            label,
            text: .constant(""),
            prompt: prompt,
            help: help,
            error: error,
            limit: nil,
            isRequired: isRequired,
            isSecure: false,
            axis: .horizontal,
            entry: .number(FormFieldNumber(
                value: value,
                entry: NumberEntry(format: format, fractionDigits: fractionDigits)
            ))
        )
    }
}

/// What a form field's value form takes: the app's number and the rules it's typed by.
struct FormFieldNumber {
    /// The number typed; nil while the field is empty.
    let value: Binding<Decimal?>
    /// The rules it's typed by.
    let entry: NumberEntry
}

/// A form field's value form: the digits typed, with the symbol or unit beside them, in the field's layout, kept to
/// a number by the ``NumberEntry`` and written to the app's value as they change.
struct FormFieldNumberInput: View {
    let number: FormFieldNumber
    let label: Text
    let prompt: Text?
    let isRequired: Bool
    let error: ValidationMessage?
    /// The form field's focus, so its focus log covers this input.
    let focus: FocusState<FormFieldInput?>.Binding

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @EnvironmentLog private var log
    /// The text in the input: the digits as typed while it has focus, the number written otherwise.
    @State private var typed = ""

    var body: some View {
        let entry = number.entry
        let affix = entry.affix(in: locale)
        let isFocused = focus.wrappedValue != nil
        let symbol = FieldLook.symbol(
            isInvalid: error != nil,
            differentiatesWithoutColor: theme.differentiatesWithoutColor
        )
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xSmall) {
            if let affix, affix.isLeading {
                FieldAffix(Text(verbatim: affix.symbol))
            }
            TextField(text: $typed, prompt: FormFieldLook.prompt(prompt)) {
                label
            }
            .textFieldStyle(.plain)
            .focused(focus, equals: .shown)
            .numberKeyboard(takesFraction: entry.takesFraction)
            .viewAccessibility(FormFieldLook.inputAccessibility(
                label: label,
                isRequired: isRequired,
                error: error,
                unit: affix.map { Text(verbatim: $0.spokenName) }
            ))
            if let affix, !affix.isLeading {
                FieldAffix(Text(verbatim: affix.symbol))
            }
            if let symbol {
                Icon(systemImage: symbol, coloring: .danger)
            }
        }
        .fieldLayout(isFocused: isFocused, isInvalid: error != nil)
        .onChange(of: number.value.wrappedValue, initial: true) { _, value in
            // The app's number, or a suggestion it set, shows at once; what's being typed stays as typed.
            if let text = entry.text(for: value, after: typed, isTyping: isFocused, in: locale) {
                typed = text
            }
        }
        .onChange(of: typed) { _, text in
            guard focus.wrappedValue != nil else { return }
            let taken = FormFieldLook.typed(text, entry: entry, locale: locale, events: FormFieldEvents(log: log))
            if taken.text != text {
                typed = taken.text
            }
            if taken.value != number.value.wrappedValue {
                number.value.wrappedValue = taken.value
            }
        }
        .onChange(of: isFocused) { _, isFocused in
            rewrite(isTyping: isFocused)
        }
        .onChange(of: locale) {
            rewrite(isTyping: isFocused)
        }
    }

    /// Writes the app's number again: ungrouped as it's typed in, so the caret never meets a group's separator, or
    /// written as the locale writes it once the person leaves; with no number, the text goes.
    private func rewrite(isTyping: Bool) {
        typed = number.entry.text(for: number.value.wrappedValue, isTyping: isTyping, in: locale)
    }
}

private extension View {
    /// The number pad on iOS, or the decimal pad where a fraction can be typed; the Mac has one keyboard.
    func numberKeyboard(takesFraction: Bool) -> some View {
        #if os(iOS)
        keyboardType(takesFraction ? .decimalPad : .numberPad)
        #else
        self
        #endif
    }
}

#Preview("Value field") {
    @Previewable @State var price: Decimal? = 2_225_000
    @Previewable @State var area: Decimal? = 1_200
    ThemesPreview {
        VStack {
            FormField(String("Asking price"), value: $price, format: .currency(code: "INR"), isRequired: true)
            FormField(String("Area"), value: $area, format: .area(.squareFeet, usage: .asProvided))
        }
        .frame(width: 300)
    }
}
