import Foundation
import Testing
@testable import NamusKitLanguage

// Each JSON fixture stays on its line, so a case reads as the file a person would write.
// swiftlint:disable line_length

/// Building an endpoint's or a link's URL: one segment per value, and never outside the base.
@Suite struct URLTests {
    func app() throws -> ValidatedApp {
        try TestProject.minimal
            .manifest(
                adding: #"""
                    "backends": { "api": { "baseURL": "https://api.example.com/v1/", "route": "direct" } },
                    "links": { "help": { "url": "https://help.example.com/articles/{articleID}", "params": { "articleID": "id" } } }
                    """#
            )
            .with(
                "data/shop.namus.json",
                #"""
                { "namus": "0.1", "kind": "data", "id": "shop",
                  "endpoints": { "item": { "backend": "api", "method": "GET", "path": ["items", { "param": "id" }],
                    "params": { "id": "id", "page": "integer?" }, "query": { "page": { "param": "page" }, "lang": "en" },
                    "response": "string" } } }
                """#
            )
            .validate()
    }

    func itemURL(_ id: String, page: Int? = nil) throws -> URL {
        var arguments: [Identifier: Value] = ["id": .string(id)]
        if let page { arguments["page"] = .integer(page) }
        return try app().url(for: "shop.item", arguments: arguments)
    }

    @Test func aValueIsOneSegmentAndTheQueryIsSorted() throws {
        #expect(try itemURL("a1", page: 2).absoluteString == "https://api.example.com/v1/items/a1?lang=en&page=2")
        #expect(try itemURL("a1").absoluteString == "https://api.example.com/v1/items/a1?lang=en")
    }

    @Test(arguments: [
        ("a/b", "a%2Fb"), ("%2F", "%252F"), ("?x=1", "%3Fx%3D1"), ("#top", "%23top"), ("...", "..."),
        ("naïve", "na%C3%AFve"), ("a b", "a%20b")
    ])
    func everyOtherCharacterIsEncoded(id: String, segment: String) throws {
        #expect(try itemURL(id).absoluteString == "https://api.example.com/v1/items/\(segment)?lang=en")
    }

    @Test(arguments: ["..", ".", ""])
    func aDotSegmentOrAnEmptyOneIsRefused(id: String) throws {
        #expect(throws: LanguageError.urlUnavailable(.dotSegment)) { try itemURL(id) }
    }

    @Test func aMissingOrUnusableValueIsRefused() throws {
        let app = try app()
        #expect(throws: LanguageError.urlUnavailable(.missingArgument)) { try app.url(for: "shop.item", arguments: [:]) }
        #expect(throws: LanguageError.urlUnavailable(.notScalar)) {
            try app.url(for: "shop.item", arguments: ["id": .list([.string("a")])])
        }
        #expect(throws: LanguageError.urlUnavailable(.unknownName)) { try app.url(for: "shop.missing", arguments: [:]) }
    }

    @Test func aLinksParameterIsOneSegmentToo() throws {
        let app = try app()
        let url = try app.url(forLink: "help", arguments: ["articleID": .string("../../admin")])
        #expect(url.absoluteString == "https://help.example.com/articles/..%2F..%2Fadmin")
        #expect(throws: LanguageError.urlUnavailable(.dotSegment)) {
            try app.url(forLink: "help", arguments: ["articleID": .string("..")])
        }
        #expect(throws: LanguageError.urlUnavailable(.missingArgument)) { try app.url(forLink: "help", arguments: [:]) }
    }

    @Test(arguments: [
        #""baseURL": "https://api.example.com/v1/../admin/""#,
        #""baseURL": "https://api.example.com/./""#
    ])
    func aBaseURLWithADotSegmentIsRefused(backend: String) {
        let project = TestProject.minimal.manifest(adding: #""backends": { "api": { \#(backend), "route": "direct" } }"#)
        #expect(project.errors().contains(.invalidFormat))
    }

    @Test(arguments: [#"".."#, #"".""#])
    func aFixedPathSegmentIsNeverOnlyDots(segment: String) {
        let data = #"""
            { "namus": "0.1", "kind": "data", "id": "shop",
              "endpoints": { "item": { "backend": "api", "method": "GET", "path": ["items", \#(segment)"], "response": "string" } } }
            """#
        let project = TestProject.minimal
            .manifest(adding: #""backends": { "api": { "baseURL": "https://api.example.com/v1/", "route": "direct" } }"#)
            .with("data/shop.namus.json", data)
        #expect(!project.errors().isEmpty)
    }
}
// swiftlint:enable line_length
