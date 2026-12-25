import Foundation
import NamusKitCore
import Testing
import NamusKitPlaces

/// What goes wrong reading or publishing area posts, as a log writes it: the case alone, since the field a backend
/// named and the wait it asked for are the backend's words, not the kit's.
@Suite("Area post errors: logged by their case alone")
struct AreaPostErrorTests {
    /// Every case, those with details given some, and the name a log writes it by.
    static let cases: [(AreaPostError, String)] = [
        (.invalid(field: "contact-phone"), "invalid"),
        (.invalid(field: nil), "invalid"),
        (.refused, "refused"),
        (.limitReached, "limitReached"),
        (.rateLimited(retryAfter: .seconds(37)), "rateLimited"),
        (.rateLimited(retryAfter: nil), "rateLimited"),
        (.unauthorized, "unauthorized"),
        (.unavailable, "unavailable"),
        (.copiesPending, "copiesPending"),
        (.tooLarge, "tooLarge"),
        (.unsupported, "unsupported"),
        (.malformed, "malformed")
    ]

    @Test("An error is logged by its case's name alone, never the field a backend named nor the wait it asked for",
          arguments: cases)
    func errorLogsCaseNamesOnly(error: AreaPostError, caseName: String) {
        let sink = InMemoryLogSink()
        let log = Log(category: "places", sink: sink, minimumLevel: .debug, now: { .distantPast })
        log.error("Couldn't publish: \(error)")
        #expect(sink.entries.map(\.message) == ["Couldn't publish: AreaPostError.\(caseName)"])
    }
}
