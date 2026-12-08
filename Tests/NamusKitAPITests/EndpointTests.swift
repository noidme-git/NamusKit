import Foundation
import Testing
@testable import NamusKitAPI

struct EndpointTests {
    let base = URL(string: "https://api.example.com/v1/") ?? URL(filePath: "/")

    // MARK: The URL

    @Test(arguments: [
        (base: "https://api.example.com/v1", path: "users", url: "https://api.example.com/v1/users"),
        (base: "https://api.example.com/v1/", path: "users", url: "https://api.example.com/v1/users"),
        (base: "https://api.example.com", path: "users/42", url: "https://api.example.com/users/42"),
        (base: "https://api.example.com/v1/", path: "/users", url: "https://api.example.com/v1/users"),
        (base: "https://api.example.com/v1/", path: "", url: "https://api.example.com/v1/"),
        (base: "https://api.example.com/v1", path: "users/", url: "https://api.example.com/v1/users/"),
        (base: "https://api.example.com:8443/v1#top", path: "users", url: "https://api.example.com:8443/v1/users"),
        (base: "http://localhost:8080", path: ".well-known/a..b/...", url: "http://localhost:8080/.well-known/a..b/..."),
    ])
    func thePathGoesUnderTheBaseURLsPath(example: (base: String, path: String, url: String)) throws {
        let base = try #require(URL(string: example.base))
        let url = try Endpoint<Void>(path: example.path).url(relativeTo: base)
        #expect(url.absoluteString == example.url)
    }

    @Test func textInThePathStaysInThePath() throws {
        let url = try Endpoint<Void>(path: "files/a b?x=1#top/100%/zoë").url(relativeTo: base)
        #expect(url.absoluteString == "https://api.example.com/v1/files/a%20b%3Fx=1%23top/100%25/zo%C3%AB")
        #expect(url.query() == nil)
        #expect(url.fragment() == nil)
    }

    @Test(arguments: ["..", "../admin", "users/../../admin", ".", "a/./b", "/.."])
    func aPathCantLeaveTheBasePath(path: String) {
        let error = #expect(throws: APIError.self) {
            try Endpoint<Void>(path: path).url(relativeTo: base)
        }
        #expect(error?.kind == .invalidURL)
    }

    @Test(arguments: ["ftp://example.com/files/", "file:///tmp/", "mailto:someone@example.com", "/v1/relative"])
    func theBaseURLMustBeAnHTTPURL(base: String) throws {
        let base = try #require(URL(string: base))
        let error = #expect(throws: APIError.self) {
            try Endpoint<Void>(path: "users").url(relativeTo: base)
        }
        #expect(error?.kind == .invalidURL)
    }

    @Test func queryValuesArriveAsWritten() throws {
        let endpoint = Endpoint<Void>(path: "search", query: [
            URLQueryItem(name: "q", value: "a+b & c=d"),
            URLQueryItem(name: "tag", value: "zoë/2"),
        ])
        let url = try endpoint.url(relativeTo: base)
        #expect(url.query(percentEncoded: true) == "q=a%2Bb%20%26%20c%3Dd&tag=zo%C3%AB%2F2")
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.queryItems?.map(\.value) == ["a+b & c=d", "zoë/2"])
    }

    @Test func queryItemsKeepTheirOrderAndAnItemWithoutAValueIsItsName() throws {
        let endpoint = Endpoint<Void>(path: "list", query: [
            URLQueryItem(name: "b", value: "2"),
            URLQueryItem(name: "a", value: "1"),
            URLQueryItem(name: "flag", value: nil),
            URLQueryItem(name: "b", value: "3"),
        ])
        #expect(try endpoint.url(relativeTo: base).query(percentEncoded: true) == "b=2&a=1&flag&b=3")
    }

    @Test func theBaseURLsOwnQueryComesFirst() throws {
        let base = try #require(URL(string: "https://api.example.com/v1/?key=abc"))
        let withItems = Endpoint<Void>(path: "items", query: [URLQueryItem(name: "page", value: "2")])
        #expect(try withItems.url(relativeTo: base).absoluteString == "https://api.example.com/v1/items?key=abc&page=2")
        #expect(try Endpoint<Void>(path: "items").url(relativeTo: base).absoluteString == "https://api.example.com/v1/items?key=abc")
    }

    // MARK: The request

    @Test func theRequestCarriesTheMethodHeadersAndBody() throws {
        let profile = Profile(id: "42", name: "Zoë")
        let endpoint = Endpoint<Void>(method: .post, path: "profiles", headers: ["X-Trace": "abc"], body: .json(profile))
        let request = try endpoint.request(relativeTo: base)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "x-trace") == "abc")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try #require(request.httpBody)
        #expect(try JSONDecoder().decode(Profile.self, from: body) == profile)
    }

    @Test func anEndpointsOwnContentTypeWins() throws {
        let endpoint = Endpoint<Void>(
            method: .post,
            path: "items",
            headers: ["content-type": "application/vnd.api+json"],
            body: .json(["count": 1])
        )
        #expect(try endpoint.request(relativeTo: base).value(forHTTPHeaderField: "Content-Type") == "application/vnd.api+json")
    }

    @Test func aBodyThatCantBeEncodedFailsBeforeAnythingIsSent() {
        let endpoint = Endpoint<Void>(method: .post, path: "readings", body: .json(["value": Double.infinity]))
        let error = #expect(throws: APIError.self) {
            try endpoint.request(relativeTo: base)
        }
        #expect(error?.kind == .encodingFailed)
    }

    @Test func idempotencyStartsFromTheMethod() {
        #expect(Endpoint<Void>(method: .put, path: "items/1").isIdempotent)
        #expect(Endpoint<Void>(method: .post, path: "items").isIdempotent == false)
        #expect(Endpoint<Void>(path: "items").method == .get)
    }

    // MARK: Reading the answer

    @Test func aDecodableResponseIsReadAsJSON() throws {
        let body = Data(#"{"id":"42","name":"Zoë"}"#.utf8)
        #expect(try Endpoint<Profile>.profile(id: "42").decode(body, makeResponse(200)) == Profile(id: "42", name: "Zoë"))
    }

    @Test func aDataResponseIsTheBodyAsItCame() throws {
        let bytes = Data([0xFF, 0x00, 0x7B])
        #expect(try Endpoint<Data>(path: "blob").decode(bytes, makeResponse(200)) == bytes)
    }

    @Test func aVoidResponseIgnoresTheBody() {
        #expect(throws: Never.self) {
            try Endpoint<Void>(path: "ping").decode(Data("not JSON".utf8), makeResponse(204))
        }
    }

    @Test func aCustomDecoderCanReadTheHeaders() throws {
        let endpoint = Endpoint<String?>(path: "items/1") { _, response in
            response.value(forHTTPHeaderField: "ETag")
        }
        #expect(try endpoint.decode(Data(), makeResponse(200, headers: ["ETag": "\"v2\""])) == "\"v2\"")
    }

    @Test func aJSONDecoderCanBeChosen() throws {
        struct Item: Decodable, Equatable, Sendable {
            var displayName: String
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let endpoint = Endpoint<Item>(path: "items/1", decoder: decoder)
        #expect(try endpoint.decode(Data(#"{"display_name":"A"}"#.utf8), makeResponse(200)) == Item(displayName: "A"))
    }
}
