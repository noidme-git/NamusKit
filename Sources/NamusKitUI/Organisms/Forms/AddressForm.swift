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
/// @FocusState private var focus: AddressForm.Part?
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
/// - States: empty or filled; parts in error, each with its message; a region saved that the app's list lacks, kept
///   first in the list; no label chosen.
/// - Interactions: type in each typed part; choose the calling code, through the app; choose a region; choose a label,
///   or tap the chosen one to clear it; turn the default on or off.
///
/// Each typed part is a ``FormField``, labelled, marked when required, with its error under it and as its hint, and
/// takes the content the system fills addresses in from. Lines are kept in order: typing a later line fills the lines
/// before it with nothing, and clearing the last lines drops them. The phone number is a ``PhoneField``, its code the
/// app's, with the label above it and its error under it. The region is a picker of the app's list, on the field
/// surface, starting at the app's prompt. The label is a ``ChipGroup`` of the app's words, of which one may be chosen.
/// The default is a switch. A part listed twice is drawn once, where it first comes.
///
/// VoiceOver reads each part by its label, with "required" after it where it is and its error as the hint; the phone
/// number as a group named by its label, its code button and number inside; the chips as a group named by their title.
/// An error that appears is read out, as a form field's is. Everything wraps and stacks at the accessibility text
/// sizes, and starts from the leading edge, so it mirrors in right-to-left languages.
///
/// It writes to the log under "ui.address-form": at notice when it shows, with how many parts; at warning each part
/// that shows a problem, by the part and the reason, as it appears; at debug each part edited, a typed one once the
/// focus leaves it changed, a chosen one as it changes. Never the address, the phone number, the calling code, a label
/// or what was typed. Its fields write their own focus, validity and taps.
///
/// Don't use it to show an address: that's an ``AddressCard``. Don't save in it: the form template's save does.
///
/// - Made of: a ``FormField`` for each typed part; a ``PhoneField`` and a `Picker` on the field layout, each with a
///   form field's label and error; a ``ChipGroup``; and a `Toggle`.
/// - Used by: an app's address forms in checkout, a profile and its saved addresses.
public struct AddressForm: View {
    /// A part of a postal address the form edits: what the form's focus moves between and scrolls to.
    public enum Part: Sendable, Hashable {
        /// Who receives deliveries there.
        case recipientName
        /// The number to call on delivery.
        case phoneNumber
        /// A street line, by its place among the lines from 0.
        case line(Int)
        /// The area within the city.
        case locality
        /// A well-known place nearby.
        case landmark
        /// The city, town or village.
        case city
        /// The state, province or region, chosen from the app's list.
        case region
        /// The postal code.
        case postalCode
        /// What the person asks of whoever delivers there.
        case instructions
        /// What the person calls the address, chosen from the app's words.
        case label
        /// Whether it's the address to use unless the person picks another.
        case isDefault
    }

    @Binding private var address: PostalAddress
    private let fields: [Field]
    private let focus: FocusState<Part?>.Binding

    /// Creates an address form.
    ///
    /// - Parameters:
    ///   - address: The address it edits, part by part.
    ///   - fields: The parts it asks for, in order, each in the app's words. A part listed twice is drawn once.
    ///   - focus: Which part has the keyboard's focus: the form's, the same a ``FormTemplate`` is given.
    public init(address: Binding<PostalAddress>, fields: [Field], focus: FocusState<Part?>.Binding) {
        _address = address
        self.fields = AddressFormLook.unique(fields)
        self.focus = focus
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var edits = FormEdits<Part>()

    /// The form's parts.
    public var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.medium) {
            ForEach(fields, id: \.part) { field in
                AddressFormPart(field: field, address: $address, focus: focus)
                    .id(field.part)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            events.shown(partCount: fields.count)
        }
        .onChange(of: AddressFormLook.problems(of: fields), initial: true) { old, new in
            for part in FormParts.newProblems(from: old, to: new, in: fields.map(\.part)) {
                if let reason = new[part] {
                    events.validationFailed(part: AddressFormLook.logName(of: part), reason: reason)
                }
            }
        }
        .onChange(of: focus.wrappedValue) { _, part in
            let edited = edits.focusMoved(to: part) { AddressFormLook.text(of: $0, in: address) }
            if let edited {
                events.edited(part: AddressFormLook.logName(of: edited))
            }
        }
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

    /// What the form writes, under its own category.
    private var events: FormPartEvents {
        FormPartEvents(log: log, category: AddressFormEvents.category)
    }

    /// A chosen part changed: written where the form shows it.
    private func chosen(_ part: Part) {
        guard fields.contains(where: { $0.part == part }) else { return }
        events.edited(part: AddressFormLook.logName(of: part))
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

/// One part of an address form, drawn as its input asks, marked for the form's focus where people type in it.
private struct AddressFormPart: View {
    let field: AddressForm.Field
    @Binding var address: PostalAddress
    let focus: FocusState<AddressForm.Part?>.Binding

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
            .focused(focus, equals: field.part)
        case .phone(let code, let onChooseCode):
            LabelledInput(label: field.label, isRequired: field.isRequired, error: field.error, naming: .asGroup) {
                PhoneField(
                    code: code,
                    number: AddressFormLook.binding(for: .phoneNumber, in: $address),
                    isValid: field.error == nil,
                    onChooseCode: onChooseCode
                )
                .focused(focus, equals: field.part)
            }
        case .region(let options, let prompt):
            LabelledInput(label: field.label, isRequired: field.isRequired, error: field.error, naming: .byInput) {
                Picker(selection: $address.region) {
                    prompt.tag("")
                    ForEach(AddressFormLook.regionOptions(options, current: address.region), id: \.self) { region in
                        Text(verbatim: region).tag(region)
                    }
                } label: {
                    field.label
                }
                .labelsHidden()
                .viewAccessibility(FormFieldLook.inputAccessibility(
                    label: field.label,
                    isRequired: field.isRequired,
                    error: field.error
                ))
                .frame(maxWidth: .infinity, alignment: .leading)
                .fieldLayout(isFocused: false, isInvalid: field.error != nil)
            }
        case .labels(let words):
            ChipGroup(
                field.label,
                options: AddressFormLook.labelOptions(words),
                selection: AddressFormLook.labelSelection(of: $address)
            )
        case .toggle:
            Toggle(isOn: $address.isDefault) {
                field.label
            }
        }
    }
}

extension View {
    /// Takes `part` of an address as the system fills addresses in: its content, and capitals where names start.
    fileprivate func addressEntry(_ part: AddressForm.Part) -> some View {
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
private func capitalization(of part: AddressForm.Part) -> TextInputAutocapitalization {
    switch part {
    case .postalCode: .characters
    case .instructions: .sentences
    case .recipientName, .phoneNumber, .line, .locality, .landmark, .city, .region, .label, .isDefault: .words
    }
}
#endif

#Preview("Address form") {
    @Previewable @State var address = PostalAddress(id: "home", lines: ["Flat 4B"], city: "Bengaluru")
    @Previewable @FocusState var focus: AddressForm.Part?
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
