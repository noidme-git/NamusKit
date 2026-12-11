import Foundation
import Testing
@testable import NamusKitLanguage

// MARK: Remote settings

/// What a remotely changed setting may decide: only what's shown. It's followed through data (state writes and
/// arguments) and through control flow (guards over effects, the rows of a list it chose, named lists and alerts).
extension ValidatorActionTests {
    /// A project whose settings has a remote `isEnabled` and `limit`, and a bundled-only `isLocal`.
    var withSettings: TestProject {
        project()
            .manifest(
                adding: #"""
                    "capabilities": ["api.send"],
                    "backends": { "api": { "baseURL": "https://api.example.com/v1/", "route": "direct" } },
                    "settings": "settings"
                    """#
            )
            .with(
                "settings.namus.json",
                #"""
                { "namus": "0.1", "kind": "settings", "id": "settings",
                  "values": {
                    "isEnabled": { "type": "bool", "default": false, "remote": true },
                    "limit": { "type": "integer", "default": 5, "range": [1, 9], "remote": true },
                    "isLocal": { "type": "bool", "default": false } },
                  "remote": {
                    "endpoint": "notes.list", "signedBy": "XGHOI0vRkvsO7pRCfAVIkPHCerTFY-i88iyrbYUa7I0",
                    "refresh": "PT6H" } }
                """#
            )
    }

    /// A button that navigates, shown when `condition` holds, or always when it's nil.
    func navigatingButton(if condition: String? = nil) -> String {
        let guardText = condition.map { #""if": { "=": "\#($0)" }, "# } ?? ""
        return #"""
            { "type": "Button", \#(guardText)"props": { "title": { "string": "home.title" } },
              "on": { "tap": [ { "do": "navigate.push", "screen": "home" } ] } }
            """#
    }

    /// Screen state with a bool `flag`, and `extra` screen keys after it (each ending in a comma).
    func flagState(_ extra: String = "") -> String {
        #""state": { "flag": { "type": "bool", "initial": false } }, \#(extra)"#
    }

    /// A list of `items`, each row drawn as `row`.
    func forEach(_ items: String, row: String) -> String {
        #"""
            { "type": "VStack", "children": [ { "type": "ForEach",
              "props": { "items": { "=": "\#(items)" }, "key": { "=": "item" } },
              "slots": { "content": \#(row) } } ] }
            """#
    }

    /// The errors of the home screen with `extra` keys and `body`, in the project with remote settings.
    func remoteErrors(extra: String = "", body: String) -> [Diagnostic.Code] {
        withSettings.home(extra: extra, body: body).errors()
    }

    // MARK: Guards over features

    @Test func aRemoteSettingDoesntDecideWhetherAFeatureIsThere() {
        let gated = #"""
            { "type": "Button", "if": { "=": "settings.isEnabled" }, "props": { "title": { "string": "home.title" } },
              "on": { "tap": \#(save(#""x""#)) } }
            """#
        #expect(remoteErrors(body: gated) == [.remoteSettingGatesFeature])
    }

    @Test func aRemoteSettingDoesntDisableAFeature() {
        let gated = #"""
            { "type": "Button", "props": { "title": { "string": "home.title" } },
              "modifiers": { "disabled": { "=": "!settings.isEnabled" } },
              "on": { "tap": [ { "do": "navigate.push", "screen": "home" } ] } }
            """#
        #expect(remoteErrors(body: gated) == [.remoteSettingGatesFeature])
    }

    @Test(arguments: ["disabled", "concealed", "skeleton"])
    func aRemoteSettingOnAContainerCoversWhatItHolds(modifier: String) {
        let gated = #"""
            { "type": "VStack", "modifiers": { "\#(modifier)": { "=": "!settings.isEnabled" } },
              "children": [ \#(navigatingButton()) ] }
            """#
        #expect(remoteErrors(body: gated) == [.remoteSettingGatesFeature])
    }

    @Test func aRemoteSettingDoesntGateANamedListThatSends() {
        let extra = #""actions": { "send": \#(save(#""x""#)) },"#
        let gated = button(#"[ { "do": "run", "actions": "send", "if": { "=": "settings.isEnabled" } } ]"#)
        #expect(remoteErrors(extra: extra, body: gated) == [.remoteSettingGatesFeature])
    }

    @Test func aRemoteSettingDoesntGateAnAlertWhoseOptionNavigates() {
        let extra = #"""
            "alerts": { "promo": { "title": { "string": "home.title" }, "buttons": [
              { "title": { "string": "home.title" }, "do": [ { "do": "navigate.push", "screen": "home" } ] } ] } },
            """#
        let gated = button(#"[ { "if": { "=": "settings.isEnabled" }, "do": "alert.show", "alert": "promo" } ]"#)
        #expect(remoteErrors(extra: extra, body: gated) == [.remoteSettingGatesFeature])
    }

    @Test func aRemoteSettingMayShowAnAlertThatOnlyCloses() throws {
        // The option shows the same alert again: the search for a guarded effect ends at the cycle.
        let extra = #"""
            "alerts": { "notice": { "title": { "string": "home.title" }, "buttons": [
              { "title": { "string": "home.title" }, "do": [ { "do": "alert.show", "alert": "notice" } ] },
              { "title": { "string": "home.title" }, "role": "cancel" } ] } },
            """#
        let gated = button(#"[ { "if": { "=": "settings.isEnabled" }, "do": "alert.show", "alert": "notice" } ]"#)
        try withSettings.home(extra: extra, body: gated).validate()
    }

    @Test func aListARemoteSettingChoseDoesntHoldAFeature() {
        let extra = #""state": { "ids": { "type": "list<id>", "initial": [] } },"#
        let body = forEach("filter(screen.ids, settings.isEnabled)", row: navigatingButton())
        #expect(remoteErrors(extra: extra, body: body) == [.remoteSettingGatesFeature])
    }

    @Test func aComponentsOwnValueFromARemoteSettingDoesntGateItsFeature() {
        let vocabulary = TestVocabulary.vocabulary { registry in
            registry.add(ComponentSchema("Card", properties: [.value("isVisible", .bool)], events: [.tap]))
        }
        let body = #"""
            { "type": "Card", "props": { "isVisible": { "=": "settings.isEnabled" } },
              "on": { "tap": [ { "do": "navigate.push", "screen": "home" } ] } }
            """#
        #expect(withSettings.home(body: body).errors(vocabulary: vocabulary) == [.remoteSettingGatesFeature])
    }

    // MARK: Writes that a later guard could read

    @Test(arguments: [
        #"{ "if": { "=": "settings.isEnabled" }, "do": "state.set", "path": "screen.flag", "value": true }"#,
        #"{ "if": { "=": "settings.isEnabled" }, "do": "state.reset", "path": "screen.flag" }"#
    ])
    func aRemoteSettingDoesntDecideAWrite(write: String) {
        let extra = flagState(#""on": { "appear": [ \#(write) ] },"#)
        #expect(remoteErrors(extra: extra, body: navigatingButton(if: "screen.flag")) == [.remoteSettingGatesFeature])
    }

    @Test func aRemoteSettingOnANodeDoesntDecideAWrite() {
        let writer = #"""
            { "type": "Button", "if": { "=": "settings.isEnabled" }, "props": { "title": { "string": "home.title" } },
              "on": { "tap": [ { "do": "state.set", "path": "screen.flag", "value": true } ] } }
            """#
        let body = #"{ "type": "VStack", "children": [ \#(writer), \#(navigatingButton(if: "screen.flag")) ] }"#
        #expect(remoteErrors(extra: flagState(), body: body) == [.remoteSettingGatesFeature])
    }

    @Test func aRowOfARemoteListDoesntWrite() {
        let extra = #"""
            "state": { "flag": { "type": "bool", "initial": false }, "ids": { "type": "list<id>", "initial": [] } },
            """#
        let row = #"""
            { "type": "Button", "props": { "title": { "string": "home.title" } },
              "on": { "tap": [ { "do": "state.set", "path": "screen.flag", "value": true } ] } }
            """#
        let body = forEach("filter(screen.ids, settings.isEnabled)", row: row)
        #expect(remoteErrors(extra: extra, body: body) == [.remoteSettingGatesFeature])
    }

    @Test func aRemoteSettingDoesntDecideABinding() {
        let toggle = #"""
            { "type": "Toggle", "if": { "=": "settings.isEnabled" },
              "props": { "title": { "string": "home.title" }, "isOn": { "bind": "screen.flag" } } }
            """#
        #expect(remoteErrors(extra: flagState(), body: toggle) == [.remoteSettingGatesFeature])
    }

    // MARK: Values carried away

    @Test func aRemoteSettingCantBeLaunderedThroughState() {
        let write = #"{ "do": "state.set", "path": "screen.flag", "value": { "=": "settings.isEnabled" } }"#
        let extra = flagState(#""on": { "appear": [ \#(write) ] },"#)
        #expect(remoteErrors(extra: extra, body: navigatingButton(if: "screen.flag")) == [.remoteSettingGatesFeature])
    }

    @Test func anElementOfARemoteListCantBeCarriedAway() {
        let extra = #"""
            "state": { "ids": { "type": "list<id>", "initial": [] }, "last": { "type": "id?", "initial": null } },
            """#
        let row = #"""
            { "type": "Button", "props": { "title": { "string": "home.title" } },
              "on": { "tap": [ { "do": "state.set", "path": "screen.last", "value": { "=": "item" } } ] } }
            """#
        let body = forEach("filter(screen.ids, settings.isEnabled)", row: row)
        #expect(remoteErrors(extra: extra, body: body) == [.remoteSettingGatesFeature])
    }

    // MARK: What a remote setting may do

    @Test func aBundledSettingOrAValueChangeIsFine() throws {
        let local = #"""
            { "type": "VStack", "children": [
              { "type": "Button", "if": { "=": "settings.isLocal" }, "props": { "title": { "string": "home.title" } },
                "on": { "tap": \#(save(#""x""#)) } },
              { "type": "VStack", "modifiers": { "disabled": { "=": "!settings.isLocal" } },
                "children": [ \#(navigatingButton()) ] },
              { "type": "Text", "if": { "=": "settings.isEnabled" }, "props": { "text": { "string": "home.title" } } }
            ] }
            """#
        try withSettings.home(body: local).validate()
    }

    // MARK: A node and its fallback

    @Test func aRemoteTextDoesntHideAFeatureBehindItsFallback() {
        let extra = #""state": { "label": { "type": "string", "initial": "" } },"#
        let button = #"""
            { "type": "Button", "props": { "title": { "=": "settings.isEnabled ? screen.label : null" } },
              "on": { "tap": [ { "do": "navigate.push", "screen": "home" } ] },
              "fallback": { "type": "Text", "props": { "text": { "string": "home.title" } } } }
            """#
        #expect(remoteErrors(extra: extra, body: button) == [.remoteSettingGatesFeature])
    }

    @Test func aRemoteTextDoesntRevealAFeatureInItsFallback() {
        let extra = #""state": { "label": { "type": "string", "initial": "" } },"#
        let text = #"""
            { "type": "Text", "props": { "text": { "=": "settings.isEnabled ? null : screen.label" } },
              "fallback": \#(navigatingButton()) }
            """#
        #expect(remoteErrors(extra: extra, body: text) == [.remoteSettingGatesFeature])
    }

    @Test func aRemoteTextWithAFallbackThatOnlyShowsIsFine() throws {
        let extra = #""state": { "label": { "type": "string", "initial": "" } },"#
        let text = #"""
            { "type": "Text", "props": { "text": { "=": "settings.isEnabled ? null : screen.label" } },
              "fallback": { "type": "Text", "props": { "text": { "string": "home.title" } } } }
            """#
        try withSettings.home(extra: extra, body: text).validate()
    }

    // MARK: A required property with no fallback

    /// Screen state with a string `label` and a list of strings `names`, which starts empty.
    var labelAndNames: String {
        #"""
            "state": { "label": { "type": "string", "initial": "" },
              "names": { "type": "list<string>", "initial": [] } },
            """#
    }

    /// A button with no fallback, whose required title is `title`, and whose tap navigates.
    func navigatingButton(title: String) -> String {
        #"""
            { "type": "Button", "props": { "title": { "=": "\#(title)" } },
              "on": { "tap": [ { "do": "navigate.push", "screen": "home" } ] } }
            """#
    }

    @Test(arguments: [
        // A remote bool picks a title that is there over one that fails (the list is empty).
        "settings.isEnabled ? screen.label : screen.names[0]",
        // A remote integer picks whether the index is in range.
        "screen.names[settings.limit]"
    ])
    func aRemoteValueInARequiredPropertyDoesntDecideAFeature(title: String) {
        let errors = remoteErrors(extra: labelAndNames, body: navigatingButton(title: title))
        #expect(errors == [.remoteSettingGatesFeature])
    }

    @Test func aRemoteValueReadAsItIsInRequiredWordsIsFine() throws {
        let button = #"""
            { "type": "Button", "props": { "title": { "string": "home.count", "args": [ { "=": "settings.limit" } ] } },
              "on": { "tap": [ { "do": "navigate.push", "screen": "home" } ] } }
            """#
        try withSettings.adding(words: ["home.count": "%lld items"]).home(body: button).validate()
    }

    @Test func aRemoteValueThatCanFailInRequiredWordsDoesntDecideAFeature() {
        let button = #"""
            { "type": "Button",
              "props": { "title": { "string": "home.name", "args": [ { "=": "screen.names[settings.limit]" } ] } },
              "on": { "tap": [ { "do": "navigate.push", "screen": "home" } ] } }
            """#
        let errors = withSettings.adding(words: ["home.name": "%@"]).home(extra: labelAndNames, body: button).errors()
        #expect(errors == [.remoteSettingGatesFeature])
    }

    @Test func aRemoteValueInARequiredPropertyOfANodeThatOnlyShowsIsFine() throws {
        let text = #"""
            { "type": "Text", "props": { "text": { "=": "settings.isEnabled ? screen.label : screen.names[0]" } } }
            """#
        try withSettings.home(extra: labelAndNames, body: text).validate()
    }

    @Test func aRemoteValueThatCanFailInAnOptionalTextPropertyDoesntDecideAFeature() {
        // Only a shape that's never unavailable is on the gate's allowlist, optional property or not.
        let row = #"""
            { "type": "ListRow",
              "props": { "title": { "string": "home.title" }, "subtitle": { "=": "screen.names[settings.limit]" } },
              "on": { "tap": [ { "do": "navigate.push", "screen": "home" } ] } }
            """#
        #expect(remoteErrors(extra: labelAndNames, body: row) == [.remoteSettingGatesFeature])
    }

    @Test func aRemoteValueReadAsItIsInOptionalWordsIsFine() throws {
        let row = #"""
            { "type": "ListRow",
              "props": { "title": { "string": "home.title" },
                "subtitle": { "string": "home.count", "args": [ { "=": "settings.limit" } ] } },
              "on": { "tap": [ { "do": "navigate.push", "screen": "home" } ] } }
            """#
        try withSettings.adding(words: ["home.count": "%lld items"]).home(body: row).validate()
    }

    // MARK: State a remote limit bounds

    /// Screen state with an integer `quantity` and a bool `flag`, and `extra` screen keys after it.
    func quantityState(_ extra: String = "") -> String {
        #"""
            "state": { "quantity": { "type": "integer", "initial": 1 }, "flag": { "type": "bool", "initial": false },
              "ids": { "type": "list<id>", "initial": [] } }, \#(extra)
            """#
    }

    /// A stepper bound to `screen.quantity`, up to the remote `limit`.
    var remoteStepper: String {
        #"""
            { "type": "Stepper", "props": { "label": { "string": "home.title" }, "value": { "bind": "screen.quantity" },
              "minimum": 1, "maximum": { "=": "settings.limit" } } }
            """#
    }

    /// The errors of the home screen holding the remote stepper and `other`.
    func boundedErrors(extra: String = "", other: String) -> [Diagnostic.Code] {
        remoteErrors(
            extra: quantityState(extra),
            body: #"{ "type": "VStack", "children": [ \#(remoteStepper), \#(other) ] }"#
        )
    }

    @Test func aRemoteLimitDoesntDecideThroughTheStateItBounds() {
        #expect(boundedErrors(other: navigatingButton(if: "screen.quantity > 5")) == [.remoteSettingGatesFeature])
    }

    @Test func stateWrittenFromBoundedStateIsBoundedToo() {
        let write = #"{ "do": "state.set", "path": "screen.flag", "value": { "=": "screen.quantity > 5" } }"#
        let writer = button("[ \(write) ]")
        let body = #"{ "type": "VStack", "children": [ \#(writer), \#(navigatingButton(if: "screen.flag")) ] }"#
        #expect(boundedErrors(other: body) == [.remoteSettingGatesFeature])
    }

    @Test func aParameterGivenBoundedStateIsBoundedToo() {
        let detail = TestProject.screen(
            "detail",
            extra: #""params": { "count": "integer" },"#,
            body: navigatingButton(if: "params.count > 5")
        )
        let push = button(
            #"[ { "do": "navigate.push", "screen": "detail", "with": { "count": { "=": "screen.quantity" } } } ]"#
        )
        let errors = withSettings.with("screens/detail.namus.json", detail)
            .home(extra: quantityState(), body: #"{ "type": "VStack", "children": [ \#(remoteStepper), \#(push) ] }"#)
            .errors()
        #expect(errors == [.remoteSettingGatesFeature])
    }

    @Test func aListBoundedStateChoseDoesntHoldAFeature() {
        let rows = forEach("take(screen.ids, screen.quantity)", row: navigatingButton())
        #expect(boundedErrors(other: rows) == [.remoteSettingGatesFeature])
    }

    @Test func aRemoteLimitMayBoundStateThatIsOnlyShownAndSent() throws {
        let send = button(save(#"{ "=": "screen.quantity > 5 ? 'many' : 'few'" }"#))
        let shown = #"""
            { "type": "Text", "props": { "text": { "string": "home.title" } }, "if": { "=": "screen.quantity > 0" } }
            """#
        let body = #"{ "type": "VStack", "children": [ \#(remoteStepper), \#(send), \#(shown) ] }"#
        try withSettings.home(extra: quantityState(), body: body).validate()
    }

    @Test func aRemoteLimitBoundsANodesOwnBinding() throws {
        let extra = #""state": { "quantity": { "type": "integer", "initial": 1 } },"#
        let stepper = #"""
            { "type": "Stepper", "props": { "label": { "string": "home.title" }, "value": { "bind": "screen.quantity" },
              "minimum": 1, "maximum": { "=": "settings.limit" } } }
            """#
        try withSettings.home(extra: extra, body: stepper).validate()
    }
}
