import Foundation
import Testing
@testable import NamusKitAPI

/// An endpoint's limit on the answer's body: the client stops reading there, fails a 2xx answer that goes on past it,
/// and cuts any other answer's body to it.
@Suite(.tags(.networking), .timeLimit(.minutes(1)))
struct APIClientResponseSizeTests {
    /// An endpoint that reads its answer's body as it came, in at most `limit` bytes.
    func blob(limit: Int?) -> Endpoint<Data> {
        var endpoint = Endpoint<Data>(path: "blob")
        endpoint.maximumResponseBytes = limit
        return endpoint
    }

    @Test func aBodyAsLongAsTheLimitIsReadWhole() async throws {
        let body = Data(repeating: 7, count: 10)
        let server = StubServer([.status(200, body: body)])
        #expect(try await makeClient(server).send(blob(limit: 10)) == body)
    }

    @Test func aBodyLongerThanTheLimitFailsAsTooLargeWithoutWaitingForItsEndOrARetry() async throws {
        let server = StubServer(otherwise: .unfinished(200, body: Data(repeating: 7, count: 11)))
        let client = makeClient(server)
        let error = await #expect(throws: APIError.self) {
            try await client.send(blob(limit: 10))
        }
        #expect(error?.kind == .responseTooLarge)
        #expect(server.requests.count == 1)
    }

    @Test func anErrorAnswersBodyIsCutToTheLimitAndTheAnswerFailsByItsStatus() async throws {
        let server = StubServer([.unfinished(404, body: Data("no such blob, and more besides".utf8))])
        let client = makeClient(server)
        let error = await #expect(throws: APIError.self) {
            try await client.send(blob(limit: 12))
        }
        guard case .unacceptableStatus(let response, let body)? = error else {
            Issue.record("Expected an unacceptable status, got \(String(describing: error))")
            return
        }
        #expect(response.statusCode == 404)
        #expect(body == Data("no such blob".utf8))
    }

    @Test func anErrorStatusWorthRetryingIsRetriedWhateverTheLengthOfItsBody() async throws {
        let server = StubServer([.unfinished(503, body: Data(repeating: 7, count: 64)), .status(200, body: Data([1]))])
        #expect(try await makeClient(server).send(blob(limit: 8)) == Data([1]))
        #expect(server.requests.count == 2)
    }

    @Test func aNegativeLimitAllowsNoBodyAtAll() async throws {
        let server = StubServer([.status(204), .status(200, body: Data([1]))])
        let client = makeClient(server)
        #expect(try await client.send(blob(limit: -1)).isEmpty)
        let error = await #expect(throws: APIError.self) {
            try await client.send(blob(limit: -1))
        }
        #expect(error?.kind == .responseTooLarge)
    }
}
