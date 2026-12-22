import Foundation
import NamusKitListings
import Testing

/// The kit's errors: which are worth trying again, what a log writes of each, and how they're kept.
struct ListingsErrorTests {
    /// A problem the backend refused, whose code and message are its own words, never logged.
    static let refusal = ListingProblem(.title, .rejected(code: "WORDING-17", message: "Mentions a phone number"))

    /// An error, whether trying again might help, and what a log writes of it.
    struct Case: Sendable {
        let error: ListingsError
        let isRetryable: Bool
        let logDescription: String

        init(_ error: ListingsError, _ isRetryable: Bool, _ logDescription: String) {
            self.error = error
            self.isRetryable = isRetryable
            self.logDescription = logDescription
        }
    }

    /// Every case, each with whether trying again might help and what a log writes of it.
    static let cases: [Case] = [
        Case(.notFound, false, "ListingsError.notFound"),
        Case(.notAllowed, false, "ListingsError.notAllowed"),
        Case(
            .invalid([refusal, ListingProblem(.photos, .tooFewChosen(minimum: 1))]),
            false,
            "ListingsError.invalid(count: 2)"
        ),
        Case(.invalidAmount, false, "ListingsError.invalidAmount"),
        Case(.allowanceNeeded(.listings), false, "ListingsError.allowanceNeeded(listings)"),
        Case(.allowanceNeeded(.placement(.sample("top-of-page"))), false, "ListingsError.allowanceNeeded(placement)"),
        Case(.allowanceNeeded(.other("video-tours")), false, "ListingsError.allowanceNeeded(other)"),
        Case(.verificationNeeded, false, "ListingsError.verificationNeeded"),
        Case(.conflict, false, "ListingsError.conflict"),
        Case(.duplicate, false, "ListingsError.duplicate"),
        Case(.limitReached, false, "ListingsError.limitReached"),
        Case(.expired, false, "ListingsError.expired"),
        Case(.rateLimited(retryAfter: .seconds(30)), true, "ListingsError.rateLimited(retryAfter: 30.0 seconds)"),
        Case(.rateLimited(retryAfter: nil), true, "ListingsError.rateLimited"),
        Case(.networkUnavailable, true, "ListingsError.networkUnavailable"),
        Case(.serverUnavailable, true, "ListingsError.serverUnavailable"),
        Case(.unauthorized, true, "ListingsError.unauthorized"),
        Case(.unsupported, false, "ListingsError.unsupported"),
        Case(.malformed, false, "ListingsError.malformed"),
        Case(.unexpected, false, "ListingsError.unexpected")
    ]

    @Test("Only waiting, a missing network, a backend that can't now, and signing in again are worth trying again")
    func retryable() {
        for item in Self.cases {
            #expect(item.error.isRetryable == item.isRetryable, "\(item.logDescription)")
        }
    }

    @Test("A log writes each error's case, with counts and waits, and never a code, a message or a purpose's words")
    func logDescriptions() {
        for item in Self.cases {
            #expect(item.error.logDescription == item.logDescription)
            for secret in ["WORDING-17", "phone number", "top-of-page", "video-tours"] {
                #expect(item.error.logDescription.contains(secret) == false)
            }
        }
    }

    @Test("Every error is kept and read back as it was")
    func roundTrips() throws {
        for item in Self.cases {
            let data = try JSONEncoder().encode(item.error)
            #expect(try JSONDecoder().decode(ListingsError.self, from: data) == item.error)
        }
    }
}
