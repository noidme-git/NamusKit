import NamusKitUI
import SwiftUI

/// The samples of the components people fill in forms with: the phone number field, with a code to choose or a fixed
/// one, the form field, for words, money,
/// an area and a year too, the cooldown button, the report form, the delivery check, a field the app checks, the
/// address form under a shop's names and the kit's own, the review composer, and an app's own input laid out as a
/// field.
enum FormSample: String, CaseIterable {
    case phoneField
    case phoneFieldInvalid
    case phoneFieldFixedCode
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
    case addressForm
    case addressFormErrors
    case addressFormKitLabels
    case reviewComposer
    case formFieldMenu
    case formFieldMenuChosen
    case checkedField
    case formFieldMoney
    case formFieldArea
    case formFieldYear
    case labelledInput
    case labelledInputError
}

/// One of the form samples, drawn with the theme above it.
struct FormSampleView: View {
    let sample: FormSample

    /// How long the cooling sample waits.
    static let wait: TimeInterval = 28
    private static let fieldWidth: CGFloat = 340
    /// Two days from Monday, 30 November 2026: a fixed arrival, so the sample draws the same each time.
    static let arrival = Date(timeIntervalSince1970: 1_796_000_000)...Date(timeIntervalSince1970: 1_796_172_800)
    /// Why an order goes back: the menu field's options.
    static let returnReasons = [
        FilterFacet.Option(id: "late", title: Text(verbatim: "Arrived late")),
        FilterFacet.Option(id: "damaged", title: Text(verbatim: "Arrived damaged")),
        FilterFacet.Option(id: "wrong", title: Text(verbatim: "Wrong item"))
    ]

    var body: some View {
        // The samples' words are shown as they are, so they never reach the kit's String Catalog.
        switch sample {
        case .phoneField:
            PhoneField(code: SamplePhoneNumber.callingCode, number: .constant(SamplePhoneNumber.national)) {}
                .frame(width: Self.fieldWidth)
        case .phoneFieldInvalid:
            PhoneField(
                code: SamplePhoneNumber.callingCode,
                number: .constant(SamplePhoneNumber.partial),
                isValid: false
            ) {}
            .frame(width: Self.fieldWidth)
        case .phoneFieldFixedCode:
            // An app for one country's numbers: its code drawn as words beside the number, with nothing to tap.
            PhoneField(
                code: SamplePhoneNumber.callingCode,
                number: .constant(SamplePhoneNumber.national),
                onChooseCode: nil
            )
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
            DeliveryCheck(postalCode: .constant(""), answer: nil) { _ in }
                .frame(width: Self.fieldWidth)
        case .deliveryCheckDeliverable:
            DeliveryCheck(postalCode: .constant("560001"), answer: DeliveryCheck.Answer(
                postalCode: "560001",
                estimate: DeliveryEstimate(
                    isDeliverable: true,
                    arrival: Self.arrival,
                    fee: Price(amount: 0, currencyCode: "INR"),
                    acceptsPaymentOnDelivery: true
                )
            )) { _ in }
            .frame(width: Self.fieldWidth)
        case .deliveryCheckUnavailable:
            DeliveryCheck(postalCode: .constant("744101"), answer: DeliveryCheck.Answer(
                postalCode: "744101",
                estimate: DeliveryEstimate(
                    isDeliverable: false,
                    notes: [Text(verbatim: "We don't deliver to islands yet.")]
                )
            )) { _ in }
            .frame(width: Self.fieldWidth)
        case .addressForm:
            AddressFormSample(address: AddressFormSample.filled, code: SamplePhoneNumber.callingCode)
                .frame(width: Self.fieldWidth)
        case .addressFormErrors:
            AddressFormSample(
                address: AddressFormSample.unfinished, code: SamplePhoneNumber.callingCode, showsProblems: true
            )
            .frame(width: Self.fieldWidth)
        case .addressFormKitLabels:
            AddressFormSample(
                address: AddressFormSample.filled, code: SamplePhoneNumber.callingCode, usesKitLabels: true
            )
            .frame(width: Self.fieldWidth)
        case .reviewComposer:
            ReviewComposerSample()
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
        case .formFieldMoney:
            FormField(
                String("Asking price"),
                value: .constant(2_225_000),
                format: .currency(code: "INR"),
                isRequired: true
            )
            .frame(width: Self.fieldWidth)
        case .formFieldArea:
            FormField(String("Area"), value: .constant(1_200), format: .area(.squareFeet, usage: .asProvided))
                .frame(width: Self.fieldWidth)
        case .formFieldYear:
            FormField(String("Year"), value: .constant(2_019), format: .year)
                .frame(width: Self.fieldWidth)
        case .labelledInput:
            // The app's chips laid out as a field: the label over them, required.
            LabelledInput(Text(verbatim: "Fuel"), isRequired: true) {
                ChipGroup(Text(verbatim: "Fuel"), options: Self.fuels, selection: .constant("Petrol"))
            }
            .frame(width: Self.fieldWidth)
        case .labelledInputError:
            // The app's date picker as a field, its help given way to the error under it.
            LabelledInput(
                Text(verbatim: "Available from"),
                help: Text(verbatim: "The first day buyers can collect it"),
                error: Self.pastDay
            ) {
                DatePicker(selection: .constant(Self.arrival.lowerBound), displayedComponents: .date) {
                    Text(verbatim: "Available from")
                }
                .labelsHidden()
            }
            .frame(width: Self.fieldWidth)
        }
    }

    /// The fuels the labelled input's chips offer.
    static let fuels = ["Petrol", "Diesel", "Electric", "Hybrid"].map {
        FilterFacet.Option(id: $0, title: Text(verbatim: $0))
    }

    /// What the labelled date says of a day before today.
    static let pastDay = ValidationMessage(String("Choose a day from today on"), reason: .other)
}

/// An address form with its own address and focus, as a form's state holds them: every kind of part, in a shop's
/// words, and, with `showsProblems`, the problems a shop's checks find.
private struct AddressFormSample: View {
    /// A delivery address filled in.
    static let filled = PostalAddress(
        id: "sample-home",
        label: "Home",
        recipientName: "Asha Rao",
        phoneNumber: SamplePhoneNumber.national,
        lines: ["Flat 4B, Lake View Apartments", "2nd Cross Road"],
        landmark: "Near the post office",
        city: "Bengaluru",
        region: "Karnataka",
        postalCode: "560038",
        countryCode: "IN",
        isDefault: true
    )
    /// A delivery address started, with no city and a postal code too short.
    static let unfinished = PostalAddress(id: "sample-new", recipientName: "Asha Rao", postalCode: "5600")
    /// The regions the sample's shop delivers to.
    static let regions = ["Karnataka", "Kerala", "Tamil Nadu", "Telangana"]

    @State private var address: PostalAddress
    @FocusState private var focus: PostalAddress.Part?
    private let code: CallingCode
    private let showsProblems: Bool
    private let usesKitLabels: Bool

    init(address: PostalAddress, code: CallingCode, showsProblems: Bool = false, usesKitLabels: Bool = false) {
        _address = State(initialValue: address)
        self.code = code
        self.showsProblems = showsProblems
        self.usesKitLabels = usesKitLabels
    }

    var body: some View {
        AddressForm(address: $address, fields: usesKitLabels ? kitLabelled : shopLabelled, focus: $focus)
    }

    /// Every part under the kit's own names, with delivery instructions of at most 120 characters.
    private var kitLabelled: [AddressFormField] {
        [
            .recipientName(isRequired: true),
            .phoneNumber(code: code) {},
            .line(0),
            .line(1),
            .landmark(),
            .city(isRequired: true),
            .region(options: Self.regions, prompt: Text(verbatim: "Choose a state")),
            .postalCode(isRequired: true),
            .instructions(limit: 120)
        ]
    }

    /// Every part under a shop's own names, with the shop's problems where it shows them.
    private var shopLabelled: [AddressFormField] {
        [
            .recipientName(Text(verbatim: "Full name"), isRequired: true),
            .phoneNumber(Text(verbatim: "Mobile number"), code: code, isRequired: true) {},
            .line(0, Text(verbatim: "Flat, house, building"), isRequired: true),
            .line(1, Text(verbatim: "Area, street")),
            .landmark(Text(verbatim: "Landmark")),
            .postalCode(
                Text(verbatim: "PIN code"),
                isRequired: true,
                error: showsProblems ? ValidationMessage(String("Enter a 6-digit PIN code"), reason: .tooShort) : nil
            ),
            .city(
                Text(verbatim: "Town or city"),
                isRequired: true,
                error: showsProblems ? ValidationMessage(String("Enter a town or city"), reason: .missing) : nil
            ),
            .region(Text(verbatim: "State"), options: Self.regions, prompt: Text(verbatim: "Choose a state")),
            .label(Text(verbatim: "Save as"), options: ["Home", "Work"]),
            .isDefault(Text(verbatim: "Use as my default address"))
        ]
    }
}

/// A review composer with its own draft and focus, as a form's state holds them: a rating with a word for each, a
/// title, the words and photos.
private struct ReviewComposerSample: View {
    /// What a shop calls each rating, from one star up.
    static let ratingWords = ["Hated it", "Didn't like it", "It was fine", "Liked it", "Loved it"]

    @State private var draft = ReviewDraft(
        rating: 4,
        title: "Fits well",
        text: "True to size, and the colour is as shown.",
        photos: [PhotoSlotGrid.Photo(id: "sample-review-photo", image: ImageReference(id: "sample-photo"))]
    )
    @FocusState private var focus: ReviewDraft.Part?

    var body: some View {
        ReviewComposer(draft: $draft, fields: [
            .rating(
                Text(verbatim: "Overall rating"),
                labels: Self.ratingWords.map { Text(verbatim: $0) },
                isRequired: true
            ),
            .title(Text(verbatim: "Title"), limit: 60),
            .text(
                Text(verbatim: "Your review"),
                help: Text(verbatim: "What did you like or dislike?"),
                limit: 500,
                isRequired: true
            ),
            .photos(Text(verbatim: "Photos"), maximum: 4, onAdd: {}, onRetry: { _ in })
        ], focus: $focus)
    }
}
