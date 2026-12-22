import Foundation
import Testing
@testable import NamusKitAPI

/// The limit on an answer's body, the endpoint's own or else the client's: the client stops reading there, fails a 2xx
/// answer that goes on past it, and cuts any other answer's body to it.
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

    // MARK: The client's limit

    /// A client on `server` whose answers' bodies hold at most `limit` bytes, unless an endpoint has its own.
    func client(_ server: StubServer, limit: Int?) -> APIClient {
        APIClient(baseURL: server.baseURL, route: server.route(), timeout: nil, maximumResponseBytes: limit)
    }

    @Test func byDefaultABodyLongerThanFourMebibytesFailsAsTooLarge() async throws {
        let server = StubServer([.status(200, body: Data(repeating: 7, count: 4 * 1_048_576 + 1))])
        let client = APIClient(baseURL: server.baseURL, route: server.route(), timeout: nil)
        let error = await #expect(throws: APIError.self) {
            try await client.send(blob(limit: nil))
        }
        #expect(error?.kind == .responseTooLarge)
    }

    @Test func theClientsLimitHoldsEveryEndpointWithoutItsOwn() async throws {
        let server = StubServer(otherwise: .unfinished(200, body: Data(repeating: 7, count: 11)))
        let error = await #expect(throws: APIError.self) {
            try await client(server, limit: 10).send(blob(limit: nil))
        }
        #expect(error?.kind == .responseTooLarge)
    }

    @Test func anEndpointsOwnLimitWinsOverTheClients() async throws {
        let body = Data(repeating: 7, count: 15)
        let server = StubServer([.status(200, body: body)])
        #expect(try await client(server, limit: 10).send(blob(limit: 20)) == body)
    }

    @Test func aClientWithoutALimitReadsABodyOfAnyLength() async throws {
        let body = Data(repeating: 7, count: 64)
        let server = StubServer([.status(200, body: body)])
        #expect(try await client(server, limit: nil).send(blob(limit: nil)) == body)
    }
}
