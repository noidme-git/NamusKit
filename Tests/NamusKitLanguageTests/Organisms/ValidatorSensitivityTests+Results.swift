import Foundation
import Testing
@testable import NamusKitLanguage

// Each JSON fixture stays on its line, so a case reads as the action a person would write.
// swiftlint:disable line_length

/// One rule decides whether what `then` reads as `result` is personal data, and the app tells a renderer the same
/// answer the validator proved the app's flows with, so the renderer never decides it itself.
extension ValidatorSensitivityTests {
    /// An action that gives `then` a result: whether it's given a sensitive value, how `then` reads the result as
    /// text, and whether the result is sensitive, as sections 4 and 9 of the specification say.
    struct Given: CustomTestStringConvertible, Sendable {
        let name: String
        let effect: String
        let sendsSensitiveValue: Bool
        var read = "result"
        let isSensitive: Bool
        var testDescription: String { name }

        /// The action, with `then` holding `actions`.
        func action(then actions: String) -> String { #"{ \#(effect), "then": [ \#(actions) ] }"# }
    }

    static let results = [
        Given(name: "a capability's result whose registration doesn't say", effect: #""do": "note.summary""#, sendsSensitiveValue: false, isSensitive: true),
        Given(name: "a capability's result that's always sensitive", effect: #""do": "contact.pick""#, sendsSensitiveValue: false, isSensitive: true),
        Given(name: "a result that follows a plain argument", effect: #""do": "note.find", "with": { "text": { "=": "'groceries'" } }"#, sendsSensitiveValue: false, isSensitive: false),
        Given(name: "a result that follows a sensitive argument", effect: #""do": "note.find", "with": { "text": { "=": "screen.draft" } }"#, sendsSensitiveValue: true, isSensitive: true),
        Given(name: "a result its kit vouches for, though given a sensitive argument", effect: #""do": "note.check", "with": { "text": { "=": "screen.draft" } }"#, sendsSensitiveValue: true, read: "result ? 'kept' : 'lost'", isSensitive: false),
        Given(name: "a capability that declares no result", effect: #""do": "note.tag", "with": { "label": { "=": "'home'" } }"#, sendsSensitiveValue: false, read: "result == null ? 'none' : 'some'", isSensitive: false),
        Given(name: "a response whose endpoint doesn't say", effect: #""do": "api.send", "endpoint": "notes.stamp", "with": { "text": { "=": "'groceries'" } }"#, sendsSensitiveValue: false, isSensitive: true),
        Given(name: "a plain response to a plain request", effect: #""do": "api.send", "endpoint": "notes.seal", "with": { "text": { "=": "'groceries'" } }"#, sendsSensitiveValue: false, isSensitive: false),
        Given(name: "a plain response to a sensitive request", effect: #""do": "api.send", "endpoint": "notes.seal", "with": { "text": { "=": "screen.draft" } }"#, sendsSensitiveValue: true, isSensitive: true),
        Given(name: "a response its endpoint says is sensitive", effect: #""do": "api.send", "endpoint": "notes.diary""#, sendsSensitiveValue: false, isSensitive: true),
        Given(name: "a permission's answer", effect: #""do": "permission.request", "permission": "camera""#, sendsSensitiveValue: false, read: "result ? 'granted' : 'refused'", isSensitive: false)
    ]

    /// For each way `then` gets a result, what `then` writes into state that isn't sensitive is refused exactly when
    /// the result is sensitive, and the app gives a renderer that same answer for the action.
    @Test(arguments: results)
    func oneRuleDecidesWhetherAResultIsSensitive(_ given: Given) throws {
        let write = #"{ "do": "state.set", "path": "screen.copy", "value": { "=": "\#(given.read)" } }"#
        let written = Self.project(body: Self.button(given.action(then: write)), declaring: "permission.request")
        #expect(written.errors() == (given.isSensitive ? [.sensitiveFlow] : []))

        let app = try Self.project(body: Self.button(given.action(then: "")), declaring: "permission.request").validate()
        let action = try #require(app.screens["home"]?.body.events["tap"]?.first)
        #expect(app.isResultSensitive(of: action.effect, givenSensitiveArguments: given.sendsSensitiveValue) == given.isSensitive)
    }

    /// An action that names an endpoint or a capability the app doesn't have gives a result treated as personal data,
    /// and one that gives `then` no value of its own gives nothing sensitive.
    @Test func aResultTheAppCantPlaceIsSensitive() throws {
        let app = try Self.project(body: Self.button(#"{ "do": "state.set", "path": "screen.copy", "value": "seen" }"#)).validate()
        #expect(app.isResultSensitive(of: .send(endpoint: "notes.gone", arguments: [:]), givenSensitiveArguments: false))
        #expect(app.isResultSensitive(of: .capability("note.gone", arguments: [:]), givenSensitiveArguments: false))
        #expect(app.isResultSensitive(of: .reload(source: "notes"), givenSensitiveArguments: true) == false)
        #expect(app.isResultSensitive(of: .openLink("help", arguments: [:]), givenSensitiveArguments: true) == false)
    }
}
// swiftlint:enable line_length
