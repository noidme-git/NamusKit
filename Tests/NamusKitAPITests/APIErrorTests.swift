import Foundation
import Testing
@testable import NamusKitAPI

struct APIErrorTests {
    @Test func theStatusCodeIsTheServersAnswer() {
        #expect(APIError.unacceptableStatus(makeResponse(404), body: Data()).statusCode == 404)
        #expect(APIError.timedOut.statusCode == nil)
    }

    @Test func retryAfterIsReadFromTheAnswer() {
        let asked = APIError.unacceptableStatus(makeResponse(429, headers: ["Retry-After": "12"]), body: Data())
        #expect(asked.retryAfter == .seconds(12))
        #expect(APIError.unacceptableStatus(makeResponse(429), body: Data()).retryAfter == nil)
        #expect(APIError.cancelled.retryAfter == nil)
    }

    static let transferFailures: [(error: any Error, kind: ErrorKind)] = [
        (URLError(.timedOut), .timedOut),
        (URLError(.cancelled), .cancelled),
        (CancellationError(), .cancelled),
        (URLError(.cannotConnectToHost), .connectionFailed(.cannotConnectToHost)),
        (URLError(.networkConnectionLost), .connectionFailed(.networkConnectionLost)),
        (TestFailure(), .connectionFailed(.unknown))
    ]

    @Test(arguments: transferFailures)
    func aFailedTransferSaysWhatWentWrong(example: (error: any Error, kind: ErrorKind)) {
        #expect(APIError(transferError: example.error).kind == example.kind)
    }

    @Test func logDescriptionsCarryNothingFromTheRequestOrTheAnswer() {
        let body = Data("someone@example.com".utf8)
        let failure = APIError.unacceptableStatus(makeResponse(500, headers: ["X-User": "someone"]), body: body)
        #expect(failure.logDescription == "status 500")
        #expect(APIError.decodingFailed(TestFailure()).logDescription == "decoding failed")
        let unreachable = APIError.connectionFailed(URLError(.cannotFindHost))
        #expect(unreachable.logDescription == "connection failed (URLError -1003)")
    }
}
