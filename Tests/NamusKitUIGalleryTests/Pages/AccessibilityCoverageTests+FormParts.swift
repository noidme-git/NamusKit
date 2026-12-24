import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension AccessibilityCoverageTests {
    /// What VoiceOver gets from the samples of the form organisms of the app's parts: each typed part's input, read by
    /// its label, "required" where it is, and its error as the hint.
    static func formPartsReading(of sample: FormSample) -> Reading {
        switch sample {
        case .addressFormErrors:
            formField(
                "Town or city",
                isRequired: true,
                error: ValidationMessage(String("Enter a town or city"), reason: .missing)
            )
        case .reviewComposer:
            formField("Your review", isRequired: true)
        case .addressFormKitLabels:
            // The first part under the kit's own name for it.
            .element(FormFieldLook.inputAccessibility(
                label: Text(AddressFormLook.fullNameWords),
                isRequired: true,
                error: nil
            ))
        default:
            formField("Full name", isRequired: true)
        }
    }
}
