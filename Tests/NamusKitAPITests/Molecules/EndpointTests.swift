import Foundation
import Testing
@testable import NamusKitAPI

/// A base URL, a path under it, and the URL they make.
struct PathExample: Sendable, CustomTestStringConvertible {
    let base: String
    let path: RequestPath
    let url: String

    var testDescription: String {
        "\"\(path)\" under \(base)"
    }
}

struct EndpointTests {
    let base = URL(string: "https://api.example.com/v1/") ?? URL(filePath: "/")

    // MARK: The URL

    static let pathExamples = [
        PathExample(base: "https://api.example.com/v1", path: "users", url: "https://api.example.com/v1/users"),
        PathExample(base: "https://api.example.com/v1/", path: "users", url: "https://api.example.com/v1/users"),
        PathExample(base: "https://api.example.com", path: "users/42", url: "https://api.example.com/users/42"),
        PathExample(base: "https://api.example.com/v1/", path: "/users", url: "https://api.example.com/v1/users"),
        PathExample(base: "https://api.example.com/v1/", path: "", url: "https://api.example.com/v1/"),
        PathExample(base: "https://api.example.com/v1", path: "users/", url: "https://api.example.com/v1/users/"),
        PathExample(
            base: "https://api.example.com:8443/v1#top",
            path: "users",
            url: "https://api.example.com:8443/v1/users"
        ),
        PathExample(
            base: "http://localhost:8080",
            path: ".well-known/a..b/...",
            url: "http://localhost:8080/.well-known/a..b/..."
        )
    ]

    @Test(arguments: pathExamples)
    func thePathGoesUnderTheBaseURLsPath(example: PathExample) throws {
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

    @Test(arguments: ["..", "../admin", "users/../../admin", ".", "a/./b", "/.."] as [RequestPath])
    func aPathCantLeaveTheBasePath(path: RequestPath) {
        let error = #expect(throws: APIError.self) {
            try Endpoint<Void>(path: path).url(relativeTo: base)
        }
        #expect(error?.kind == .invalidURL)
    }

    // MARK: Values in the path

    static let valueExamples: [(value: String, encoded: String)] = [
        ("report/2026.pdf", "report%2F2026.pdf"),
        ("me/settings", "me%2Fsettings"),
        ("42;admin", "42%3Badmin"),
        ("a+b", "a%2Bb"),
        ("x=1,y:z@w", "x%3D1%2Cy%3Az%40w"),
        ("zoë 1?#%", "zo%C3%AB%201%3F%23%25"),
        ("A-z_0.9~", "A-z_0.9~"),
        ("...", "...")
    ]

    @Test(arguments: valueExamples)
    func anInterpolatedValueStaysInsideItsSegment(example: (value: String, encoded: String)) throws {
        let url = try Endpoint<Void>(path: "files/\(example.value)/meta").url(relativeTo: base)
        #expect(url.absoluteString == "https://api.example.com/v1/files/\(example.encoded)/meta")
    }

    @Test func valuesOfAnyKindAreWrittenAsTheirDescription() throws {
        let id = try #require(UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F"))
        let url = try Endpoint<Void>(path: "users/\(42)/devices/\(id)").url(relativeTo: base)
        #expect(url.absoluteString == "https://api.example.com/v1/users/42/devices/" + id.uuidString)
    }

    @Test(arguments: [".", "..", ""])
    func aValueThatWouldClimbOrGoMissingIsRefused(value: String) {
        let error = #expect(throws: APIError.self) {
            try Endpoint<Void>(path: "files/\(value)").url(relativeTo: base)
        }
        #expect(error?.kind == .invalidURL)
    }

    @Test func literalTextKeepsTheCharactersAPathAllows() throws {
        let url = try Endpoint<Void>(path: "items;v=2/users:activate/@me/a+b,c").url(relativeTo: base)
        #expect(url.absoluteString == "https://api.example.com/v1/items;v=2/users:activate/@me/a+b,c")
    }

    @Test func aSubpathKeepsItsSlashesAndEncodesEachSegment() throws {
        let file = "docs/a b/c;d.md"
        let url = try Endpoint<Void>(path: "contents/\(subpath: file)").url(relativeTo: base)
        #expect(url.absoluteString == "https://api.example.com/v1/contents/docs/a%20b/c%3Bd.md")
    }

    @Test(arguments: ["../etc/passwd", "a/../../b", "a/./b", "..", ""])
    func aSubpathCantClimbOrGoMissing(subpath: String) {
        let error = #expect(throws: APIError.self) {
            try Endpoint<Void>(path: "contents/\(subpath: subpath)").url(relativeTo: base)
        }
        #expect(error?.kind == .invalidURL)
    }

    @Test func aPathInterpolatedIntoAnotherKeepsItsStructure() throws {
        let owner: RequestPath = "owners/\("a/b")"
        let url = try Endpoint<Void>(path: "\(owner)/items").url(relativeTo: base)
        #expect(url.absoluteString == "https://api.example.com/v1/owners/a%2Fb/items")
        let missing: RequestPath = "owners/\("")"
        let error = #expect(throws: APIError.self) {
            try Endpoint<Void>(path: "\(missing)/items").url(relativeTo: base)
        }
        #expect(error?.kind == .invalidURL)
    }

    @Test func aPathDescribesItselfPercentEncoded() {
        let path: RequestPath = "files/\("a/b c")"
        #expect(path.description == "files/a%2Fb%20c")
        #expect(("users/\(42)" as RequestPath) == "users/42")
        #expect(("users/\("a/b")" as RequestPath) != "users/a/b")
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
            URLQueryItem(name: "tag", value: "zoë/2")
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
            URLQueryItem(name: "b", value: "3")
        ])
        #expect(try endpoint.url(relativeTo: base).query(percentEncoded: true) == "b=2&a=1&flag&b=3")
    }

    @Test func theBaseURLsOwnQueryComesFirst() throws {
        let base = try #require(URL(string: "https://api.example.com/v1/?key=abc"))
        let withItems = Endpoint<Void>(path: "items", query: [URLQueryItem(name: "page", value: "2")])
        let withoutItems = Endpoint<Void>(path: "items")
        #expect(try withItems.url(relativeTo: base).absoluteString == "https://api.example.com/v1/items?key=abc&page=2")
        #expect(try withoutItems.url(relativeTo: base).absoluteString == "https://api.example.com/v1/items?key=abc")
    }

    // MARK: The request

    @Test func theRequestCarriesTheMethodHeadersAndBody() throws {
        let profile = Profile(id: "42", name: "Zoë")
        let headers = ["X-Trace": "abc"]
        let endpoint = Endpoint<Void>(method: .post, path: "profiles", headers: headers, body: .json(profile))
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
        let request = try endpoint.request(relativeTo: base)
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/vnd.api+json")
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

    @Test func anEndpointReadsABodyOfAnyLengthByDefault() {
        #expect(Endpoint<Data>(path: "items").maximumResponseBytes == nil)
    }

    @Test func beingAWriteStartsFromTheMethod() {
        #expect(Endpoint<Void>(method: .post, path: "items").isWrite)
        #expect(Endpoint<Void>(method: .delete, path: "items/1").isWrite)
        #expect(Endpoint<Void>(method: HTTPMethod(rawValue: "PROPFIND"), path: "items").isWrite)
        #expect(Endpoint<Void>(path: "items").isWrite == false)
        #expect(Endpoint<Void>(method: .head, path: "items").isWrite == false)
    }

    // MARK: Reading the answer

    @Test func aDecodableResponseIsReadAsJSON() throws {
        let body = Data(#"{"id":"42","name":"Zoë"}"#.utf8)
        let profile = try Endpoint<Profile>.profile(id: "42").decode(body, makeResponse(200))
        #expect(profile == Profile(id: "42", name: "Zoë"))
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
        let item = try endpoint.decode(Data(#"{"display_name":"A"}"#.utf8), makeResponse(200))
        #expect(item == Item(displayName: "A"))
    }
}
