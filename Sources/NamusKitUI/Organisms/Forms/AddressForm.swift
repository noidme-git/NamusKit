import NamusKitCore
import SwiftUI

/// The parts of a postal address people fill in, as the app lists them, each in the app's words: what they type, the
/// phone number with the app's calling code, the region from the app's list, a label from the app's words, and
/// whether it's the address to use unless they pick another.
///
/// The app passes the address as a binding, the fields it asks for in the order it wants them, and the focus of the
/// form around it. Put it in a ``FormTemplate``'s section, which saves, sums up the problems and moves people through
/// the fields with Return: give the template the same focus and the parts people type in, in order, and the problems
/// the app's checks find, as each field shows its own. The kit checks nothing and looks nothing up: the app gives each
/// part's label, whether it must be filled in, and its error; the calling code and the list of codes to choose from;
/// the regions; and the words of the labels, which the address keeps as given.
///
/// ```swift
/// @FocusState private var focus: PostalAddress.Part?
///
/// FormTemplate(
///     focus: $focus,
///     fields: [.recipientName, .phoneNumber, .line(0), .line(1), .landmark, .postalCode, .city],
///     problems: draft.problems,
///     hasChanges: draft.hasChanges
/// ) {
///     Section {
///         AddressForm(address: $draft.address, fields: [
///             .recipientName(Text("Full name"), isRequired: true, error: draft.error(for: .recipientName)),
///             .phoneNumber(Text("Mobile number"), code: draft.callingCode, isRequired: true) {
///                 isChoosingCode = true
///             },
///             .line(0, Text("Flat, house, building"), isRequired: true),
///             .line(1, Text("Area, street")),
///             .landmark(Text("Landmark")),
///             .postalCode(Text("PIN code"), isRequired: true, error: draft.error(for: .postalCode)),
///             .city(Text("Town or city"), isRequired: true),
///             .region(Text("State"), options: states, prompt: Text("Choose a state")),
///             .label(Text("Save as"), options: [homeWord, workWord]),
///             .isDefault(Text("Use as my default address"))
///         ], focus: $focus)
///     }
/// } bar: { form in
///     ActionBar(primary: BarAction("Save Address") { form.save() })
/// } save: {
///     try await addresses.save(draft.address)
/// }
/// ```
///
/// A form of more than one address, or of an address and other fields, keeps its own fields as the template's focus
/// and wraps each form's parts in them, so Return and the summary of problems move through every field in order:
///
/// ```swift
/// AddressForm(address: $order.delivery, fields: deliveryFields, focus: $focus, equals: CheckoutField.delivery)
/// AddressForm(address: $order.billing, fields: billingFields, focus: $focus, equals: CheckoutField.billing)
/// FormField("Email", text: $order.email).formField(CheckoutField.email, focus: $focus)
/// ```
///
/// - States: empty or filled; parts in error, each with its message; a region or a label saved that the app's list
///   lacks, kept first in the list; no label chosen.
/// - Interactions: type in each typed part; choose the calling code, through the app; choose a region from the menu
///   anywhere on its field; choose a label, or tap the chosen one to clear it; turn the default on or off.
///
/// Each typed part is a ``FormField``, labelled, marked when required, with its error under it and as its hint, and
/// takes the content the system fills addresses in from. Lines are kept in order: typing a later line fills the lines
/// before it with nothing, and clearing the last lines drops them. The phone number is a ``PhoneField``, its code the
/// app's, with the label above it and its error under it. The region is a menu of the app's list across the field,
/// showing the region chosen, or the app's prompt until one is. The label is a ``ChipGroup`` of the app's words, of
/// which one may be chosen. The default is a switch. A part listed twice is drawn once, where it first comes.
///
/// VoiceOver reads each part by its label, with "required" after it where it is and its error as the hint; the region
/// with the region chosen, or the prompt, as its value; the phone number as a group named by its label, its code
/// button and number inside; the chips as a group named by their title. An error that appears is read out, as a form
/// field's is. Everything wraps and stacks at the accessibility text sizes, and starts from the leading edge, so it
/// mirrors in right-to-left languages.
///
/// It writes to the log under "ui.address-form": at notice when it shows, with how many parts; at warning each part
/// that shows a problem, by the part and the reason, as it appears; at debug each part edited, a typed one once the
/// focus leaves it changed, a chosen one as it changes. Never the address, the phone number, the calling code, a label
/// or what was typed. Its fields write their own focus, validity and taps.
///
/// Don't use it to show an address: that's an ``AddressCard``. Don't save in it: the form template's save does.
///
/// - Made of: a ``FormField`` for each typed part; a ``PhoneField`` and a `Menu` of a `Picker` on the field layout,
///   each with a form field's label and error; a ``ChipGroup``; and a `Toggle`.
/// - Used by: an app's address forms in checkout, a profile and its saved addresses.
public struct AddressForm<Focus: Hashable>: View {
    @Binding private var address: PostalAddress
    private let fields: [Field]
    private let focus: FocusState<Focus?>.Binding
    private let focusValue: (PostalAddress.Part) -> Focus

    /// Creates an address form whose parts are fields of a larger form, such as a checkout's delivery address.
    ///
    /// - Parameters:
    ///   - address: The address it edits, part by part.
    ///   - fields: The parts it asks for, in order, each in the app's words. A part listed twice is drawn once.
    ///   - focus: Which field has the keyboard's focus: the form's, the same a ``FormTemplate`` is given.
    ///   - focusValue: Each part's field in the form's focus, such as `CheckoutField.delivery`, which wraps the part.
    ///     Give each address form of one form its own, so no two parts share a field.
    public init(
        address: Binding<PostalAddress>,
        fields: [Field],
        focus: FocusState<Focus?>.Binding,
        equals focusValue: @escaping (PostalAddress.Part) -> Focus
    ) {
        _address = address
        self.fields = FormParts.unique(fields)
        self.focus = focus
        self.focusValue = focusValue
    }

    @EnvironmentLog private var log

    /// The form's parts.
    public var body: some View {
        FormPartStack(
            fields: fields,
            focus: focus,
            focusValue: focusValue,
            text: { [address = $address] in AddressFormLook.text(of: $0, in: address.wrappedValue) },
            logName: AddressFormLook.logName(of:),
            category: AddressFormEvents.category,
            content: { field in
                AddressFormPart(field: field, address: $address, focus: focus, focusValue: focusValue(field.part))
            }
        )
        .onChange(of: address.region) {
            chosen(.region)
        }
        .onChange(of: address.label) {
            chosen(.label)
        }
        .onChange(of: address.isDefault) {
            chosen(.isDefault)
        }
    }

    /// A chosen part changed: written where the form shows it.
    private func chosen(_ part: PostalAddress.Part) {
        guard fields.contains(where: { $0.part == part }) else { return }
        FormPartEvents(log: log, category: AddressFormEvents.category).edited(part: AddressFormLook.logName(of: part))
    }
}

extension AddressForm where Focus == PostalAddress.Part {
    /// Creates an address form whose parts are the form's fields: the form's focus is a part of the address.
    ///
    /// - Parameters:
    ///   - address: The address it edits, part by part.
    ///   - fields: The parts it asks for, in order, each in the app's words. A part listed twice is drawn once.
    ///   - focus: Which part has the keyboard's focus: the form's, the same a ``FormTemplate`` is given.
    public init(address: Binding<PostalAddress>, fields: [Field], focus: FocusState<PostalAddress.Part?>.Binding) {
        self.init(address: address, fields: fields, focus: focus, equals: { $0 })
    }
}

/// How one part of an address form is filled in.
enum AddressFormInput {
    /// Typed, along `axis`, with at most `limit` characters where there is one.
    case typed(axis: Axis, limit: Int? = nil)
    /// A phone number after the app's calling code, which a tap asks the app to change.
    case phone(code: CallingCode, onChooseCode: () -> Void)
    /// A region from the app's list, starting at its prompt.
    case region(options: [String], prompt: Text)
    /// One of the app's words for addresses, as chips.
    case labels([String])
    /// A switch.
    case toggle
}

/// One part of an address form, drawn as its input asks, marked for the form's focus, as `focusValue`, where people
/// type in it.
private struct AddressFormPart<Focus: Hashable>: View {
    let field: AddressForm<Focus>.Field
    @Binding var address: PostalAddress
    let focus: FocusState<Focus?>.Binding
    let focusValue: Focus

    var body: some View {
        switch field.input {
        case .typed(let axis, let limit):
            FormField(
                field.label,
                text: AddressFormLook.binding(for: field.part, in: $address),
                error: field.error,
                limit: limit,
                isRequired: field.isRequired,
                axis: axis
            )
            .addressEntry(field.part)
            .focused(focus, equals: focusValue)
        case .phone(let code, let onChooseCode):
            LabelledInput(label: field.label, isRequired: field.isRequired, error: field.error, naming: .asGroup) {
                PhoneField(
                    code: code,
                    number: AddressFormLook.binding(for: .phoneNumber, in: $address),
                    isValid: field.error == nil,
                    onChooseCode: onChooseCode
                )
                .focused(focus, equals: focusValue)
            }
        case .region(let options, let prompt):
            LabelledInput(label: field.label, isRequired: field.isRequired, error: field.error, naming: .byInput) {
                AddressFormRegion(
                    label: field.label,
                    region: $address.region,
                    options: AddressFormLook.choices(options, keeping: address.region),
                    prompt: prompt,
                    isInvalid: field.error != nil
                )
            }
        case .labels(let words):
            ChipGroup(
                field.label,
                options: AddressFormLook.labelOptions(words, current: address.label),
                selection: AddressFormLook.labelSelection(of: $address)
            )
        case .toggle:
            Toggle(isOn: $address.isDefault) {
                field.label
            }
        }
    }
}

/// The region, chosen from the app's list: a menu across the field, as the kit's other fields are drawn, showing the
/// region chosen, or the app's prompt in the quieter text colour until one is, with a chevron saying it opens a list.
/// A tap anywhere on the field opens it, and the system lists the regions there with a checkmark on the chosen one.
private struct AddressFormRegion: View {
    let label: Text
    @Binding var region: String
    let options: [String]
    let prompt: Text
    let isInvalid: Bool

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let shape = theme.corners.shape(for: .field)
        Menu {
            Picker(selection: $region) {
                prompt.tag("")
                ForEach(options, id: \.self) { region in
                    Text(verbatim: region).tag(region)
                }
            } label: {
                label
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: theme.spacing.xSmall) {
                AddressFormLook.regionShown(region, prompt: prompt)
                    .textLook(AddressFormLook.regionLook(isChosen: !region.isEmpty))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Icon(systemImage: AddressFormLook.regionSymbol, textStyle: .caption)
            }
            .fieldLayout(isFocused: false, isInvalid: isInvalid)
            .contentShape(shape)
        }
        .menuStyle(.button)
        .buttonStyle(MarkButtonStyle(focusShape: shape))
        .viewAccessibility(AddressFormLook.regionAccessibility(region, prompt: prompt))
    }
}

extension View {
    /// Takes `part` of an address as the system fills addresses in: its content, and capitals where names start.
    fileprivate func addressEntry(_ part: PostalAddress.Part) -> some View {
        #if os(iOS)
        textContentType(AddressFormLook.contentType(of: part))
            .textInputAutocapitalization(capitalization(of: part))
        #else
        self
        #endif
    }
}

#if os(iOS)
/// Where capitals start as people type `part`: each word of a name or a place, each sentence of instructions, and
/// every character of a postal code, as postal codes with letters are written.
private func capitalization(of part: PostalAddress.Part) -> TextInputAutocapitalization {
    switch part {
    case .postalCode: .characters
    case .instructions: .sentences
    case .recipientName, .phoneNumber, .line, .locality, .landmark, .city, .region, .label, .isDefault: .words
    }
}
#endif

#Preview("Address form") {
    @Previewable @State var address = PostalAddress(id: "home", lines: ["Flat 4B"], city: "Bengaluru")
    @Previewable @FocusState var focus: PostalAddress.Part?
    ThemesPreview {
        AddressForm(address: $address, fields: [
            .recipientName(Text(verbatim: "Full name"), isRequired: true),
            .phoneNumber(Text(verbatim: "Mobile number"), code: CallingCode(region: Locale.Region("IN"), number: 91)) {
            },
            .line(0, Text(verbatim: "Flat, house, building"), isRequired: true),
            .city(Text(verbatim: "Town or city"), isRequired: true),
            .region(
                Text(verbatim: "State"),
                options: ["Karnataka", "Kerala"],
                prompt: Text(verbatim: "Choose a state")
            ),
            .label(Text(verbatim: "Save as"), options: ["Home", "Work"]),
            .isDefault(Text(verbatim: "Use as my default address"))
        ], focus: $focus)
        .frame(width: 340)
    }
}
