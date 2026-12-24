import Foundation
import NamusKitCore
import Testing
@testable import NamusKitMedia

/// The errors a ``PhotoHost`` throws, and its refusal of a photo that keeps metadata, write their case and nothing
/// else, at the level a log gives each.
@Suite("Media errors from a photo host")
struct MediaErrorHostTests {
    @Test("A host's error writes its case name only, never the wait it asks for", arguments: [
        (MediaError.hostUnavailable, "MediaError.hostUnavailable"),
        (.hostRefused, "MediaError.hostRefused"),
        (.rateLimited(retryAfter: .seconds(30)), "MediaError.rateLimited"),
        (.rateLimited(retryAfter: nil), "MediaError.rateLimited"),
        (.unauthorized, "MediaError.unauthorized"),
        (.tooLarge, "MediaError.tooLarge"),
        (.metadataNotRemoved, "MediaError.metadataNotRemoved")
    ])
    func describesByCaseOnly(error: MediaError, expected: String) {
        #expect(error.logDescription == expected)
        #expect(error.description == expected)
    }

    @Test(
        "A host out of reach, a refusal or a wait is a warning; a refused credential or kept metadata, an error",
        arguments: [
            (MediaError.hostUnavailable, LogLevel.warning),
            (.hostRefused, .warning),
            (.rateLimited(retryAfter: .seconds(30)), .warning),
            (.tooLarge, .warning),
            (.unauthorized, .error),
            (.metadataNotRemoved, .error)
        ]
    )
    func logsAtItsLevel(error: MediaError, level: LogLevel) {
        #expect(error.logLevel == level)
    }
}
