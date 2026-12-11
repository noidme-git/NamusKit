import Foundation
import Testing
@testable import NamusKitLanguage

// MARK: Remote values and fragments

/// A `Fragment` node is gated like any other node: its arguments are its values, and only a bounded value read as it
/// is lets it through, followed into the fragment's parameter.
extension ValidatorActionTests {
    @Test func aRemoteSettingIsntPassedToAFragment() {
        let fragment = #"""
            { "namus": "0.1", "kind": "fragment", "id": "gate", "params": { "flag": "bool" },
              "body": \#(navigatingButton(if: "params.flag")) }
            """#
        let body = #"{ "type": "Fragment", "props": { "fragment": "gate", "flag": { "=": "settings.isEnabled" } } }"#
        #expect(
            withSettings.with("fragments/gate.namus.json", fragment).home(body: body).errors()
                == [.remoteSettingGatesFeature]
        )
    }

    /// A fragment `probe` whose parameter `title` titles a button that navigates.
    var titledFragment: String {
        #"""
            { "namus": "0.1", "kind": "fragment", "id": "probe", "params": { "title": "string" },
              "body": { "type": "Button", "props": { "title": { "=": "params.title" } },
                "on": { "tap": [ { "do": "navigate.push", "screen": "home" } ] } } }
            """#
    }

    @Test func aFragmentArgumentThatCanFailDoesntDecideAFeature() {
        let state = #"""
            "state": { "quantity": { "type": "integer", "initial": 1 },
              "names": { "type": "list<string>", "initial": [] } },
            """#
        let insert = #"""
            { "type": "Fragment",
              "props": { "fragment": "probe", "title": { "=": "screen.names[10 - screen.quantity]" } } }
            """#
        let errors = withSettings.with("fragments/probe.namus.json", titledFragment)
            .home(extra: state, body: #"{ "type": "VStack", "children": [ \#(remoteStepper), \#(insert) ] }"#)
            .errors()
        #expect(errors == [.remoteSettingGatesFeature])
    }

    @Test func boundedStateGivenAsItIsToAFragmentIsFine() throws {
        let fragment = #"""
            { "namus": "0.1", "kind": "fragment", "id": "probe", "params": { "count": "integer" },
              "body": { "type": "Button",
                "props": { "title": { "string": "home.count", "args": [ { "=": "params.count" } ] } },
                "on": { "tap": [ { "do": "navigate.push", "screen": "home" } ] } } }
            """#
        let insert = #"{ "type": "Fragment", "props": { "fragment": "probe", "count": { "=": "screen.quantity" } } }"#
        try withSettings.adding(words: ["home.count": "%lld items"]).with("fragments/probe.namus.json", fragment)
            .home(
                extra: #""state": { "quantity": { "type": "integer", "initial": 1 } },"#,
                body: #"{ "type": "VStack", "children": [ \#(remoteStepper), \#(insert) ] }"#
            )
            .validate()
    }
}
