import Foundation
import Testing
@testable import NamusKitAPI

struct RequestBodyTests {
    @Test func formFieldsAreEncodedTheWayBrowsersEncodeThem() throws {
        let body = RequestBody.form([
            URLQueryItem(name: "name", value: "Zoë Smith"),
            URLQueryItem(name: "note", value: "a+b&c=d*~"),
            URLQueryItem(name: "empty", value: nil),
        ])
        let encoded = try body.encode()
        #expect(body.contentType == "application/x-www-form-urlencoded")
        #expect(String(decoding: encoded, as: UTF8.self) == "name=Zo%C3%AB+Smith&note=a%2Bb%26c%3Dd*%7E&empty=")
    }

    @Test func bytesAreSentAsTheyAre() throws {
        let bytes = Data([1, 2, 3])
        #expect(try RequestBody.data(bytes).encode() == bytes)
        #expect(RequestBody.data(bytes).contentType == "application/octet-stream")
        #expect(RequestBody.data(bytes, contentType: "image/png").contentType == "image/png")
    }

    @Test func jsonIsWrittenWithTheGivenEncoder() throws {
        struct Item: Encodable, Sendable {
            var displayName: String
        }
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let body = RequestBody.json(Item(displayName: "A"), encoder: encoder)
        let encoded = try body.encode()
        #expect(body.contentType == "application/json")
        #expect(String(decoding: encoded, as: UTF8.self) == #"{"display_name":"A"}"#)
    }

    @Test func aBodyIsMadeEachTimeItsEncoded() throws {
        let counter = Counter()
        let body = RequestBody(contentType: nil) {
            Data("\(counter.increment())".utf8)
        }
        #expect(try body.encode() == Data("1".utf8))
        #expect(try body.encode() == Data("2".utf8))
        #expect(body.contentType == nil)
    }
}
