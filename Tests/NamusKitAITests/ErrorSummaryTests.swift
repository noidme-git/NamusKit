import Foundation
import FoundationModels
import Testing
@testable import NamusKitAI

struct ErrorSummaryTests {
    /// A Swift error is named by its type, without its module, and its case: never by the text its payload carries.
    @Test func aSwiftErrorIsNamedByTypeAndCase() {
        let error = LanguageModelSession.GenerationError.guardrailViolation(.init(debugDescription: "secret words"))
        #expect(ErrorSummary.text(for: error) == "LanguageModelSession.GenerationError.guardrailViolation")
    }

    /// A case without a payload is named too, unless its type prints itself, which could say anything; anything
    /// that isn't an enum is named by its type.
    @Test func casesWithoutAPayloadAreNamedOnlyWhenThatIsSafe() {
        #expect(ErrorSummary.text(for: FixtureError.offline) == "FixtureError.offline")
        #expect(ErrorSummary.text(for: DescribedError.leaked) == "DescribedError")
        #expect(ErrorSummary.text(for: StreamedError.leaked) == "StreamedError")
        #expect(ErrorSummary.text(for: CancellationError()) == "CancellationError")
    }

    /// A Foundation error, or one a framework passes on as an NSError, is named by its domain and code, never its
    /// description.
    @Test func foundationErrorsAreNamedByDomainAndCode() {
        #expect(ErrorSummary.text(for: URLError(.timedOut)) == "NSURLErrorDomain -1001")
        #expect(ErrorSummary.text(for: CocoaError(.fileNoSuchFile)) == "NSCocoaErrorDomain 4")
        let framework = NSError(
            domain: "FoundationModels.LanguageModelError",
            code: -1,
            userInfo: [NSLocalizedDescriptionKey: "secret words"]
        )
        #expect(ErrorSummary.text(for: framework) == "FoundationModels.LanguageModelError -1")
    }

    /// The errors beneath a Foundation error follow it, by domain and code, only so deep.
    @Test func underlyingErrorsFollowOnlySoDeep() {
        let timeout = NSError(
            domain: NSURLErrorDomain,
            code: -1001,
            userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: 60)]
        )
        #expect(ErrorSummary.text(for: timeout) == "NSURLErrorDomain -1001 ← NSPOSIXErrorDomain 60")

        var nested = NSError(domain: "Level0", code: 0)
        for level in 1...6 {
            nested = NSError(domain: "Level\(level)", code: level, userInfo: [NSUnderlyingErrorKey: nested])
        }
        #expect(ErrorSummary.text(for: nested) == "Level6 6 ← Level5 5 ← Level4 4 ← Level3 3")
    }
}
