import Foundation
import Testing
@testable import NamusKitLanguage

// Each JSON fixture stays on its line, so a case reads as the file a person would write.
// swiftlint:disable line_length

/// What an endpoint says of its response, read once, decides `api.send`'s result and a source's value by one rule.
extension ValidatorSensitivityTests {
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
