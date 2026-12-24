import NamusKitCore
import SwiftUI

/// An input that isn't typed, laid out as a ``FormField`` is: the label above it, with a mark where it must be filled
/// in, then the input, then the error or the help, which VoiceOver hears as the error appears or changes. Chips, a
/// choice list, a slider, a date, a switch, a rating, photos, or an app's own control.
///
/// ```swift
/// LabelledInput("Fuel", error: fuelError, isRequired: true) {
///     ChipGroup("Fuel", options: fuels, selection: $fuel)
/// }
/// LabelledInput("Available from", help: Text("The first day it can be collected.")) {
///     DatePicker("Available from", selection: $date, displayedComponents: .date)
/// }
/// LabelledInput("Mobile number", naming: .asGroup) {
///     PhoneField(code: code, number: $number) { choosingCode = true }
/// }
/// ```
///
/// The label sits above the input in the label role, with a mark after it when the input is required; under the input,
/// the error, with its symbol, in the danger tone, or else the help, in the help role. The roles and space come from
/// the ``FormFieldTokens``, as a form field's do. The input's own labels are hidden with SwiftUI's `labelsHidden()`,
/// since its label is drawn above: a system control drops its label, and the kit's ``ChipGroup``, ``ChoiceGroup`` and
/// ``RangeSlider`` drop their titles, as they do under any heading that names them. Everything starts at the leading
/// edge, so it mirrors in right-to-left languages, and the label and the footer wrap at every text size.
///
/// The label above is drawn only: what VoiceOver hears of the input is this view's one job, as a form field's is. The
/// input is named by the label, `byInput`, as chips, a picker or a rating are: the label, with "required" after it
/// where it is, its error as the hint, and its value its own; Voice Control answers to the label. Or it's read as a
/// group the label names, `asGroup`, as a phone number's code and number are, with the error as the group's hint.
/// Either way VoiceOver never reads the label twice. When an error appears or changes, VoiceOver hears it, as a form
/// field's; never as the input appears with one. Give the input the same title as the frame, `ChipGroup("Fuel", …)`
/// in `LabelledInput("Fuel")`, so its name is right whichever label VoiceOver takes.
///
/// It writes to the log under "ui.form-field", as a form field does: at warning as an error appears or its reason
/// changes, with the reason, and at debug as it turns valid again. Never the label, the input's value or the error's
/// words.
///
/// Don't use it for typed words or a number: that's a ``FormField``. Don't put it around a ``FormField``, which is
/// framed already.
///
/// - Made of: a form field's label and footer, around the app's input or a form field's own.
/// - Used by: ``FormField``, ``CheckedField``, ``CouponField``'s applied code, ``AddressForm``'s phone number,
///   ``ReviewComposer``'s rating and photos, and an app's forms.
public struct LabelledInput<Input: View>: View {
    /// How VoiceOver finds the input's name.
    public enum Naming: Sendable, Hashable {
        /// The input is named by the label, keeping its own value, as chips, a picker or a rating are.
        case byInput
        /// The input is read as a group the label names, with what's inside it after, as a code and a number are.
        case asGroup
    }

    private let label: Text
    private let help: Text?
    private let error: ValidationMessage?
    private let isRequired: Bool
    /// How VoiceOver names the input; nil for one of a form field's own, which names itself and keeps its labels.
    private let naming: Naming?
    private let count: Int
    private let limit: Int?
    private let input: Input

    /// Creates a frame labelled by a localized string from the app's main bundle.
    public init(
        _ labelKey: LocalizedStringKey,
        help: Text? = nil,
        error: ValidationMessage? = nil,
        isRequired: Bool = false,
        naming: Naming = .byInput,
        @ViewBuilder input: () -> Input
    ) {
        self.init(Text(labelKey), help: help, error: error, isRequired: isRequired, naming: naming, input: input)
    }

    /// Creates a frame labelled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ labelResource: LocalizedStringResource,
        help: Text? = nil,
        error: ValidationMessage? = nil,
        isRequired: Bool = false,
        naming: Naming = .byInput,
        @ViewBuilder input: () -> Input
    ) {
        self.init(Text(labelResource), help: help, error: error, isRequired: isRequired, naming: naming, input: input)
    }

    /// Creates a frame labelled by a string shown as it is.
    @_disfavoredOverload
    public init<Label: StringProtocol>(
        _ label: Label,
        help: Text? = nil,
        error: ValidationMessage? = nil,
        isRequired: Bool = false,
        naming: Naming = .byInput,
        @ViewBuilder input: () -> Input
    ) {
        self.init(Text(label), help: help, error: error, isRequired: isRequired, naming: naming, input: input)
    }

    /// Creates a frame labelled by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - label: What the input takes, above it.
    ///   - help: How to fill it in, under the input while there's no error; none by default.
    ///   - error: Why what's chosen can't be used, under the input and as its hint; nil while it's fine.
    ///   - isRequired: Whether it must be filled in: its label is marked, and VoiceOver says "required".
    ///   - naming: How VoiceOver names the input; `byInput` by default.
    ///   - input: The input, whose own labels the frame hides, since its label is drawn above.
    public init(
        _ label: Text,
        help: Text? = nil,
        error: ValidationMessage? = nil,
        isRequired: Bool = false,
        naming: Naming = .byInput,
        @ViewBuilder input: () -> Input
    ) {
        self.init(
            label,
            help: help,
            error: error,
            isRequired: isRequired,
            naming: Optional(naming),
            count: 0,
            limit: nil,
            input: input
        )
    }

    /// Creates a frame for one of a form field's own inputs, given a nil `naming`: one that names itself, whose labels
    /// stay as they are, with a counter of `count` characters given a `limit`.
    init(
        _ label: Text,
        help: Text?,
        error: ValidationMessage?,
        isRequired: Bool,
        naming: Naming?,
        count: Int,
        limit: Int?,
        @ViewBuilder input: () -> Input
    ) {
        self.label = label
        self.help = help
        self.error = error
        self.isRequired = isRequired
        self.naming = naming
        self.count = count
        self.limit = limit
        self.input = input()
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @AccessibilityFocusState private var isReadingError: Bool

    /// The label, the input and what's under it.
    public var body: some View {
        let tokens = theme.components.formField
        let isOverLimit = FormFieldLook.isOverLimit(count: count, limit: limit)
        VStack(alignment: .leading, spacing: tokens.spacing(in: theme)) {
            FormFieldLabel(label: label, isRequired: isRequired, role: tokens.resolvedLabelTextRole)
            framedInput
            FormFieldFooter(
                help: help,
                error: error,
                count: count,
                limit: limit,
                helpRole: tokens.resolvedHelpTextRole,
                isReadingError: $isReadingError
            )
        }
        .onChange(of: error?.reason, initial: true) { previous, reason in
            FieldEvents(log: log, category: FormFieldEvents.category).validationChanged(from: previous, to: reason)
        }
        .onChange(of: error.map(FormFieldLook.Announced.init)) { previous, announced in
            guard let error, FormFieldLook.announces(from: previous, to: announced) else { return }
            FormFieldLook.announce(error, locale: locale, announcer: announcer) {
                isReadingError = true
            }
        }
        .onChange(of: isOverLimit, initial: true) { wasOverLimit, isOverLimit in
            FormFieldEvents(log: log).limitChanged(from: wasOverLimit, to: isOverLimit)
        }
    }

    /// The input: an app's with its labels hidden and named as `naming` says; a form field's own as it is.
    @ViewBuilder private var framedInput: some View {
        if let naming {
            input
                .labelsHidden()
                .viewAccessibility(accessibility(naming))
        } else {
            input
        }
    }

    /// What VoiceOver hears of the input, by how it's named. The naming is fixed for each input, so the kind of
    /// element never changes while it's shown.
    private func accessibility(_ naming: Naming) -> ViewAccessibility {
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

#Preview("Labelled input") {
    @Previewable @State var fuel: String? = "Petrol"
    let fuels = ["Petrol", "Diesel", "Electric"].map { FilterFacet.Option(id: $0, title: Text(verbatim: $0)) }
    ThemesPreview {
        LabelledInput(String("Fuel"), isRequired: true) {
            ChipGroup(String("Fuel"), options: fuels, selection: $fuel)
        }
        .frame(width: 300)
    }
}
