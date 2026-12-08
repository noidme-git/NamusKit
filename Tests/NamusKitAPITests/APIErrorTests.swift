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

    static let descriptions: [(error: APIError, description: String)] = [
        (.unacceptableStatus(makeResponse(500), body: Data()), "unacceptable status 500"),
        (.connectionFailed(URLError(.cannotFindHost)), "connection failed (URLError -1003)"),
        (.credentialUnavailable(TestFailure()), "credential unavailable"),
        (.signingFailed(TestFailure()), "signing failed"),
        (.decodingFailed(TestFailure()), "response decoding failed"),
        (.routeUnavailable, "network route unavailable")
    ]

    @Test(arguments: descriptions)
    func anErrorDescribesItselfByItsCaseAndCode(example: (error: APIError, description: String)) {
        #expect(String(describing: example.error) == example.description)
        #expect(String(reflecting: example.error) == example.description)
    }

    /// An error whose own description carries personal data.
    struct RevealingFailure: Error, CustomStringConvertible {
        var description: String {
            "someone@example.com"
        }
    }

    @Test func describingAnErrorWritesNothingFromTheRequestOrTheAnswer() throws {
        let url = try #require(URL(string: "https://api.example.com/v1/people/someone?email=someone%40example.com"))
        let response = try #require(HTTPURLResponse(
            url: url,
            statusCode: 404,
            httpVersion: "HTTP/1.1",
            headerFields: ["Set-Cookie": "session=abc123"]
        ))
        let failures: [APIError] = [
            .unacceptableStatus(response, body: Data("someone@example.com".utf8)),
            .connectionFailed(URLError(.cannotFindHost, userInfo: [NSURLErrorFailingURLErrorKey: url])),
            .decodingFailed(RevealingFailure()),
            .credentialUnavailable(RevealingFailure()),
            .signingFailed(RevealingFailure())
        ]
        for failure in failures {
            for text in [String(describing: failure), String(reflecting: failure), "\(failure)"] {
                for secret in ["someone", "example.com", "people", "session", "abc123"] {
                    #expect(text.contains(secret) == false, "\(text) carries \(secret)")
                }
            }
        }
    }
}
