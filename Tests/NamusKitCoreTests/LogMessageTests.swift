import Foundation
import Testing
@testable import NamusKitCore

enum SampleError: Error {
    case missing
    case rejected(reason: String)
}

enum TalkativeError: Error, CustomStringConvertible {
    case leaked

    var description: String {
        "Alice's diary"
    }
}

struct ParseFailure: Error {
    let line: String
}

struct CodedFailure: CustomNSError {
    static var errorDomain: String {
        "com.example.coded"
    }

    var errorCode: Int {
        7
    }
}

struct LogMessageTests {
    let redactor = Redactor(salt: testSalt)

    func text(_ message: LogMessage, redactor: Redactor? = nil) -> String {
        message.rendered(with: redactor)
    }

    // MARK: Text and values

    @Test func literalTextIsWrittenAsItIs() {
        #expect(text("Started") == "Started")
        #expect(text(LogMessage("Built elsewhere")) == "Built elsewhere")
    }

    @Test func valuesAreWrittenAsTheyDescribeThemselves() {
        let name = "drafts"
        #expect(text("count=\(42) name=\(name) on=\(true) ratio=\(0.5)") == "count=42 name=drafts on=true ratio=0.5")
    }

    // MARK: Identifiers

    @Test func redactedIdentifiersAreWrittenAsTokens() {
        #expect(text("for \(redacted: "peer-42")", redactor: redactor) == "for <id:48ee1f>")
    }

    @Test func redactedIdentifiersAreHiddenWithoutARedactor() {
        #expect(text("for \(redacted: "peer-42")") == "for <redacted>")
    }

    @Test func redactedDataIsHashedAsItsBytes() {
        #expect(text("key \(redacted: Data([0, 1, 2, 255]))", redactor: redactor) == "key <id:0c4a42>")
    }

    @Test func aRedactedUUIDIsHashedFromItsString() throws {
        let id = try #require(UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF"))
        #expect(text("\(redacted: id)", redactor: redactor) == redactor.redact(id.uuidString))
    }

    @Test func theIdentifiersValueNeverReachesTheText() {
        let written = text("user \(redacted: "alice@example.com") signed in", redactor: redactor)
        #expect(written.contains("alice") == false)
    }

    // MARK: Errors

    @Test func aSwiftErrorCaseIsWrittenWithoutItsPayload() {
        let error = SampleError.rejected(reason: "Alice's file")
        #expect(text("failed: \(error)") == "failed: SampleError.rejected")
    }

    @Test func aSwiftErrorCaseWithoutAPayloadIsWrittenByName() {
        #expect(text("failed: \(SampleError.missing)") == "failed: SampleError.missing")
    }

    @Test func anErrorKnownOnlyAsAnyErrorIsSummarisedToo() {
        let error: any Error = SampleError.missing
        #expect(text("failed: \(error)") == "failed: SampleError.missing")
    }

    @Test func anErrorThatDescribesItselfIsWrittenByItsTypeAlone() {
        #expect(text("failed: \(TalkativeError.leaked)") == "failed: TalkativeError")
    }

    @Test func anErrorThatIsNotAnEnumIsWrittenByItsType() {
        #expect(text("failed: \(ParseFailure(line: "secret"))") == "failed: ParseFailure")
    }

    @Test func aFoundationErrorIsWrittenAsDomainAndCodeThenThoseBeneathIt() {
        let error = NSError(domain: NSCocoaErrorDomain, code: 640, userInfo: [
            NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: 28),
            NSFilePathErrorKey: "/Users/someone/Secret.txt",
            NSLocalizedDescriptionKey: "Couldn't save Secret.txt"
        ])
        let written = text("save failed: \(error)")
        #expect(written == "save failed: NSCocoaErrorDomain 640 ← NSPOSIXErrorDomain 28")
        #expect(written.contains("Secret") == false)
    }

    @Test func aCocoaErrorIsWrittenAsDomainAndCode() {
        #expect(text("\(CocoaError(.fileNoSuchFile))") == "NSCocoaErrorDomain 4")
    }

    @Test func anErrorWithADomainOfItsOwnIsWrittenAsDomainAndCode() {
        #expect(text("\(CodedFailure())") == "com.example.coded 7")
    }

    @Test func underlyingErrorsAreFollowedFourDeep() {
        var error = NSError(domain: "level6", code: 6)
        for level in (1...5).reversed() {
            error = NSError(domain: "level\(level)", code: level, userInfo: [NSUnderlyingErrorKey: error])
        }
        #expect(text("\(error)") == "level1 1 ← level2 2 ← level3 3 ← level4 4")
    }
}
