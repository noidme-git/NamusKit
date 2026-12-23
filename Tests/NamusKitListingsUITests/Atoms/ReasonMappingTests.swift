import NamusKitListings
import NamusKitListingsUI
import NamusKitUI
import Testing

/// A listing's problem as the kind of message its field shows.
struct ReasonMappingTests {
    @Test(
        "Each problem has the reason its field marks it with",
        arguments: [
            (ListingProblem.Kind.missing, ValidationMessage.Reason.missing),
            (.tooFewChosen(minimum: 2), .missing),
            (.tooShort(minimum: 5), .tooShort),
            (.tooLong(maximum: 60), .tooLong),
            (.tooManyChosen(maximum: 2), .tooLong),
            (.belowMinimum(10), .format),
            (.aboveMaximum(20_000), .format),
            (.notOnStep(5), .format),
            (.tooEarly, .format),
            (.tooLate, .format),
            (.wrongKind, .format),
            (.notAnOption, .format),
            (.notApplicable, .other),
            (.fixed, .other),
            (.rejected(code: "blocked-word", message: nil), .other)
        ]
    )
    func reason(_ kind: ListingProblem.Kind, _ reason: ValidationMessage.Reason) {
        #expect(ValidationMessage.Reason(kind) == reason)
    }
}
