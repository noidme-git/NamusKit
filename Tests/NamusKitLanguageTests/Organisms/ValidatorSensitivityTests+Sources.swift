import Foundation
import Testing
@testable import NamusKitLanguage

// Each JSON fixture stays on its line, so a case reads as the file a person would write.
// swiftlint:disable line_length

/// What an endpoint says of its response, read once, decides `api.send`'s result and a source's value by one rule; a
/// screen's data that's sensitive is told to whatever keeps or draws it, and is never kept on disk.
extension ValidatorSensitivityTests {
    /// A data file with an endpoint on the backend that allows sensitive values, and a source of it kept in `storage`.
    static func cached(_ storage: String) -> String {
        #"{ "namus": "0.1", "kind": "data", "id": "kept", "endpoints": { "search": { "backend": "vault", "method": "GET", "path": ["search"], "params": { "text": "string" }, "query": { "q": { "param": "text" } }, "response": "string", "sensitive": false } }, "sources": { "search": { "endpoint": "search", "cache": { "storage": "\#(storage)" } } } }"#
    }

    /// A request of `source` as the screen's data `found`, with `text`.
    static func found(_ source: String, with text: String) -> String {
        #""found": { "source": "\#(source)", "with": { "text": { "=": "\#(text)" } } }"#
    }

    /// The screen's `found`, shown once loaded, kept in the screen's sensitive draft when a person taps.
    static let keepsFound = loaded("found") { #"{ "do": "state.set", "path": "screen.draft", "value": { "=": "\#($0)" } }"# }

    /// What a source gives back for a request that sent a sensitive value is sensitive, so it's never kept on disk: a
    /// source cached there refuses such a request, at its `with`, and takes one that sends nothing personal; one
    /// cached in memory takes both. A source sensitive on its own is refused where it's defined, and only there.
    @Test func aSourceAskedWithASensitiveValueKeepsNothingOnDisk() throws {
        let refused = Self.project(body: Self.keepsFound, data: Self.found("kept.search", with: "screen.draft"))
            .with("data/kept.namus.json", Self.cached("disk"))
        let errors = refused.diagnostics().filter { $0.severity == .error }
        #expect(errors.map(\.code) == [.sensitivePersisted])
        #expect(errors.map(\.file) == ["screens/home.namus.json"])
        #expect(errors.map(\.pointer.description) == ["/data/found/with"])

        try Self.project(body: Self.keepsFound, data: Self.found("kept.search", with: "'groceries'"))
            .with("data/kept.namus.json", Self.cached("disk")).validate()
        try Self.project(body: Self.keepsFound, data: Self.found("kept.search", with: "screen.draft"))
            .with("data/kept.namus.json", Self.cached("memory")).validate()

        let markedSensitive = Self.cached("disk").replacingOccurrences(of: #""cache": { "storage": "disk" }"#, with: #""cache": { "storage": "disk" }, "sensitive": true"#)
        let once = Self.project(body: Self.keepsFound, data: Self.found("kept.search", with: "screen.draft"))
            .with("data/kept.namus.json", markedSensitive).diagnostics().filter { $0.severity == .error }
        #expect(once.map(\.file) == ["data/kept.namus.json"])
        #expect(once.map(\.code) == [.sensitivePersisted])
    }

    /// The app tells which of a screen's data is sensitive as a whole, as the validator proved, so a renderer and a
    /// loader never work it out again: a source the screen asks with a sensitive value, and one whose endpoint says
    /// its every response is. A source asked with plain values, one whose records only mark fields, a name the
    /// screen doesn't read and a screen that doesn't exist are not.
    @Test func theAppTellsWhichOfAScreensDataIsSensitive() throws {
        let data = [
            Self.found("notes.search", with: "screen.draft"),
            #""listed": { "source": "notes.search", "with": { "text": { "=": "screen.copy" } } }"#,
            #""kept": { "source": "notes.journal" }"#,
            #""headline": { "source": "notes.headline" }"#
        ].joined(separator: ", ")
        let app = try Self.project(body: Self.keepsFound, data: data).validate()
        #expect(app.isSensitive(data: "found", on: "home"))
        #expect(app.isSensitive(data: "kept", on: "home"))
        #expect(app.isSensitive(data: "listed", on: "home") == false)
        #expect(app.isSensitive(data: "headline", on: "home") == false)
        #expect(app.isSensitive(data: "notes", on: "home") == false)
        #expect(app.isSensitive(data: "elsewhere", on: "home") == false)
        #expect(app.isSensitive(data: "found", on: "other") == false)
    }

    /// The endpoint `kept.search` of a valid app, with `key` after its response: nothing, or its `sensitive` key.
    static func endpoint(with key: String) throws -> DataDefinition.Endpoint {
        let file = #"{ "namus": "0.1", "kind": "data", "id": "kept", "endpoints": { "search": { "backend": "vault", "method": "GET", "path": ["search"], "response": "string"\#(key) } } }"#
        let app = try project(body: #"{ "type": "Spacer" }"#).with("data/kept.namus.json", file).validate()
        return try #require(app.endpoint(named: "kept.search"))
    }

    /// The `sensitive` key that states `mark`, written after an endpoint's response.
    static func key(stating mark: DataDefinition.ResponseMark) -> String {
        switch mark {
        case .plain: #", "sensitive": false"#
        case .sensitive: #", "sensitive": true"#
        case .unstated: ""
        }
    }

    /// An endpoint's `sensitive` key is read once, into one of three marks.
    @Test(arguments: [(#", "sensitive": false"#, DataDefinition.ResponseMark.plain), (#", "sensitive": true"#, .sensitive), ("", .unstated)])
    func anEndpointsKeyIsReadIntoItsMark(_ key: String, _ mark: DataDefinition.ResponseMark) throws {
        #expect(try Self.endpoint(with: key).responseMark == mark)
    }

    /// One rule decides, from an endpoint's mark, whether its response is sensitive as `api.send`'s result and as a
    /// source's value, as sections 4 and 9 of the specification state: a sensitive mark always; a plain one only when
    /// the request sent a sensitive value; and no mark always for `api.send`, and for a source only when its request
    /// sent one, since a source states its own.
    @Test(arguments: [
        (DataDefinition.ResponseMark.sensitive, DataDefinition.ResponseReader.send, false, true),
        (.sensitive, .source, false, true),
        (.plain, .send, false, false),
        (.plain, .send, true, true),
        (.plain, .source, false, false),
        (.plain, .source, true, true),
        (.unstated, .send, false, true),
        (.unstated, .source, false, false),
        (.unstated, .source, true, true)
    ])
    func oneRuleDecidesWhetherAResponseIsSensitive(
        _ mark: DataDefinition.ResponseMark,
        _ reader: DataDefinition.ResponseReader,
        _ sentSensitiveValue: Bool,
        _ isSensitive: Bool
    ) throws {
        let endpoint = try Self.endpoint(with: Self.key(stating: mark))
        #expect(endpoint.isResponseSensitive(sentSensitiveValue: sentSensitiveValue, readBy: reader) == isSensitive)
    }
}
// swiftlint:enable line_length
