import NamusKitCore
import NamusKitModeration
import Testing

/// What a log writes for a moderation error: its type and case, and never a value it carries.
struct ModerationErrorTests {
    @Test(
        "A log writes an error as its type and case name",
        arguments: [
            (ModerationError.unavailable, "ModerationError.unavailable"),
            (.refused, "ModerationError.refused"),
            (.rateLimited(retryAfter: nil), "ModerationError.rateLimited"),
            (.invalidCatalogue, "ModerationError.invalidCatalogue"),
            (.unknownReason, "ModerationError.unknownReason"),
            (.duplicate, "ModerationError.duplicate"),
            (.listFull, "ModerationError.listFull"),
            (.storeFailed, "ModerationError.storeFailed"),
            (.invalidReport, "ModerationError.invalidReport")
        ]
    )
    func caseNames(_ error: ModerationError, _ expected: String) {
        #expect(error.logDescription == expected)
    }

    @Test("A log never writes the wait a refusal carries")
    func noValue() {
        let error = ModerationError.rateLimited(retryAfter: .seconds(4_321))
        #expect(error.logDescription == "ModerationError.rateLimited")
    }
}
