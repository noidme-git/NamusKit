import SwiftUI

/// The samples of the components people fill in forms with: the phone number field, the form field, the cooldown
/// button, the report form, the delivery check and a field the app checks.
enum FormSample: String, CaseIterable {
    case phoneField
    case phoneFieldInvalid
    case formField
    case formFieldHelp
    case formFieldError
    case formFieldOverLimit
    case formFieldSecure
    case formFieldMultiline
    case cooldownButtonCooling
    case cooldownButtonReady
    case reportForm
    case deliveryCheck
    case deliveryCheckDeliverable
    case deliveryCheckUnavailable
    case formFieldMenu
    case formFieldMenuChosen
    case checkedField
}

/// One of the form samples, drawn with the theme above it.
struct FormSampleView: View {
    let sample: FormSample

    /// India's calling code.
    static let india = CallingCode(region: Locale.Region("IN"), number: 91)
    /// How long the cooling sample waits.
    static let wait: TimeInterval = 28
    private static let fieldWidth: CGFloat = 340
    /// Two days from Monday, 30 November 2026: a fixed arrival, so the sample draws the same each time.
    static let arrival = Date(timeIntervalSince1970: 1_796_000_000)...Date(timeIntervalSince1970: 1_796_172_800)
    /// Why an order goes back: the menu field's options.
    static let returnReasons = [
        FormField.Option(id: "late", title: Text(verbatim: "Arrived late")),
        FormField.Option(id: "damaged", title: Text(verbatim: "Arrived damaged")),
        FormField.Option(id: "wrong", title: Text(verbatim: "Wrong item"))
    ]

    var body: some View {
        // The samples' words are shown as they are, so they never reach the kit's String Catalog.
        switch sample {
        case .phoneField:
            PhoneField(code: Self.india, number: .constant("98765 43210")) {}
                .frame(width: Self.fieldWidth)
        case .phoneFieldInvalid:
            PhoneField(code: Self.india, number: .constant("98765"), isValid: false) {}
                .frame(width: Self.fieldWidth)
        case .formField:
            FormField(Text(verbatim: "Name"), text: .constant("Asha"), limit: 50, isRequired: true)
                .frame(width: Self.fieldWidth)
        case .formFieldHelp:
            FormField(
                Text(verbatim: "Email"),
                text: .constant(""),
                prompt: Text(verbatim: "name@example.com"),
                help: Text(verbatim: "We'll send a code to check it.")
            )
            .frame(width: Self.fieldWidth)
        case .formFieldError:
            FormField(
                Text(verbatim: "Email"),
                text: .constant("asha@"),
                error: ValidationMessage(String("Enter an email address like name@example.com"), reason: .format)
            )
            .frame(width: Self.fieldWidth)
        case .formFieldOverLimit:
            FormField(Text(verbatim: "Nickname"), text: .constant("Ashalatha R"), limit: 8)
                .frame(width: Self.fieldWidth)
        case .formFieldSecure:
            FormField(Text(verbatim: "Password"), text: .constant("correct horse"), isSecure: true)
                .frame(width: Self.fieldWidth)
        case .formFieldMultiline:
            FormField(
                Text(verbatim: "About me"),
                text: .constant("I teach music and love long walks."),
                limit: 500,
                axis: .vertical
            )
            .frame(width: Self.fieldWidth)
        case .cooldownButtonCooling:
            CooldownButton(Text(verbatim: "Resend code"), availableAt: .now.addingTimeInterval(Self.wait)) {}
        case .cooldownButtonReady:
            CooldownButton(Text(verbatim: "Resend code"), availableAt: .distantPast) {}
        case .reportForm:
            ReportForm(Text(verbatim: "Why are you reporting this?"), reasons: [
                ReportForm.Reason(id: "spam", title: Text(verbatim: "Spam")),
                ReportForm.Reason(id: "fake", title: Text(verbatim: "Fake profile"))
            ]) { _, _ in
            }
            .frame(width: 340, height: 520)
        case .deliveryCheck:
            DeliveryCheck(postalCode: .constant(""), estimate: nil) { _ in }
                .frame(width: Self.fieldWidth)
        case .deliveryCheckDeliverable:
            DeliveryCheck(postalCode: .constant("560001"), estimate: DeliveryEstimate(
                isDeliverable: true,
                arrival: Self.arrival,
                fee: Price(amount: 0, currencyCode: "INR"),
                acceptsPaymentOnDelivery: true
            )) { _ in }
            .frame(width: Self.fieldWidth)
        case .deliveryCheckUnavailable:
            DeliveryCheck(postalCode: .constant("744101"), estimate: DeliveryEstimate(
                isDeliverable: false,
                notes: [Text(verbatim: "We don't deliver to islands yet.")]
            )) { _ in }
            .frame(width: Self.fieldWidth)
        case .formFieldMenu:
            FormField(
                Text(verbatim: "Reason"),
                selection: .constant(nil),
                options: Self.returnReasons,
                placeholder: Text(verbatim: "Select a reason"),
                error: ValidationMessage(String("Choose a reason"), reason: .missing),
                isRequired: true
            )
            .frame(width: Self.fieldWidth)
        case .formFieldMenuChosen:
            FormField(
                Text(verbatim: "Reason"),
                selection: .constant("damaged"),
                options: Self.returnReasons,
                placeholder: Text(verbatim: "Select a reason")
            )
            .frame(width: Self.fieldWidth)
        case .checkedField:
            // A payment ID typed and waiting for the app's check.
            CheckedField(
                Text(verbatim: "Payment ID"),
                text: .constant("asha@bank"),
                actionTitle: Text(verbatim: "Verify")
            ) { _ in
                .accepted(Text(verbatim: "Asha Kumar"))
            }
            .frame(width: Self.fieldWidth)
        }
    }
}
