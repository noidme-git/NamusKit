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

enum Uploads {
    enum Failure: Error {
        case rejected(reason: String)
    }
}

/// An error that writes a safe detail of its own, and leaves its message text out.
enum UploadError: LoggableError {
    case rejected(status: Int, body: String)

    var logDescription: String {
        switch self {
        case .rejected(let status, _): "UploadError.rejected \(status)"
        }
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
    }

    @Test func numbersBooleansDurationsAndLevelsAreWrittenAsTheyAre() {
        let count: UInt8 = 42
        let ratio: Float = 0.25
        let message: LogMessage = """
            count=\(count) offset=\(-7) on=\(true) ratio=\(ratio) seconds=\(0.5) \
            took=\(Duration.milliseconds(1_500)) level=\(LogLevel.warning)
            """
        #expect(text(message) == "count=42 offset=-7 on=true ratio=0.25 seconds=0.5 took=1.5 seconds level=warning")
    }

    @Test func publicValuesAreWrittenAsTheyDescribeThemselves() throws {
        let route = "direct"
        let status = try #require(URL(string: "https://example.com/status"))
        let written = text("route=\(public: route) checked=\(public: status)")
        #expect(written == "route=direct checked=https://example.com/status")
    }

    @Test func publicTextIsNeverRedacted() {
        #expect(text("route=\(public: "direct")", redactor: redactor) == "route=direct")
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

    @Test func anOptionalErrorIsWrittenWithoutItsPayload() {
        // As a completion handler's `(any Error)?` arrives.
        let error: (any Error)? = SampleError.rejected(reason: "Alice's diary")
        #expect(text("failed: \(error)") == "failed: SampleError.rejected")
    }

    @Test func anOptionalErrorOfAKnownTypeIsWrittenWithoutItsPayload() {
        let error: SampleError? = .rejected(reason: "Alice's diary")
        #expect(text("failed: \(error)") == "failed: SampleError.rejected")
    }

    @Test func anOptionalFoundationErrorIsWrittenAsDomainAndCode() {
        let error: NSError? = NSError(domain: NSCocoaErrorDomain, code: 4, userInfo: [
            NSFilePathErrorKey: "/Users/someone/Diary.txt"
        ])
        #expect(text("failed: \(error)") == "failed: NSCocoaErrorDomain 4")
    }

    @Test func noErrorIsWrittenAsNil() {
        let error: (any Error)? = nil
        #expect(text("finished, error: \(error)") == "finished, error: nil")
    }

    @Test func theErrorOfAFailedResultIsWrittenWithoutItsPayload() {
        // A result has no plain interpolation, so its payload can't reach a log by accident: write its error instead.
        let result: Result<Data, SampleError> = .failure(.rejected(reason: "Alice's diary"))
        let message: LogMessage = switch result {
        case .success(let data): "uploaded \(data.count) bytes"
        case .failure(let error): "upload failed: \(error)"
        }
        #expect(text(message) == "upload failed: SampleError.rejected")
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

    @Test func aNestedErrorIsWrittenWithTheTypesItIsIn() {
        let error = Uploads.Failure.rejected(reason: "Alice's photo")
        #expect(text("failed: \(error)") == "failed: Uploads.Failure.rejected")
    }

    @Test func aPrivateErrorIsWrittenByItsOwnTypeName() {
        #expect(text("failed: \(HiddenError.hidden)") == "failed: HiddenError.hidden")
    }

    @Test func aLoggableErrorWritesItsOwnSummary() {
        let error = UploadError.rejected(status: 413, body: "Alice's photo is too large")
        #expect(text("upload failed: \(error)") == "upload failed: UploadError.rejected 413")
    }

    @Test func anUnexpectedCoreErrorIsWrittenWithItsDomainAndCode() {
        let error = CoreError.unexpected(domain: NSOSStatusErrorDomain, code: -25_300)
        #expect(text("\(error)") == "CoreError.unexpected NSOSStatusErrorDomain -25300")
    }

    @Test func otherCoreErrorsAreWrittenByCaseWithoutTheirPaths() {
        #expect(text("\(CoreError.timedOut)") == "CoreError.timedOut")
        #expect(text("\(CoreError.invalidPath("Alice/diary.txt"))") == "CoreError.invalidPath")
        #expect(text("\(CoreError.pathConflict("Alice"))") == "CoreError.pathConflict")
    }
}

/// An error only this file can see, whose full type name has a part that isn't a name.
private enum HiddenError: Error {
    case hidden
}
