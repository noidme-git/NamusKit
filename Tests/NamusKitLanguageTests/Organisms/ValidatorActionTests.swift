import Foundation
import Testing
@testable import NamusKitLanguage

// Each JSON fixture stays on its line, so a case reads as the file a person would write.
// swiftlint:disable line_length

/// Actions, capabilities and triggers, and where sensitive values may go. What remote settings may decide is in
/// `ValidatorRemoteSettingsTests.swift`.
@Suite struct ValidatorActionTests {
    /// A project with a backend, an endpoint that writes and one that reads, and a link. `saveStatement` is written
    /// after the writing endpoint's response, such as `, "sensitive": false`.
    func project(
        allowsSensitive: Bool = false,
        capabilities: [String] = ["api.send"],
        saveStatement: String = ""
    ) -> TestProject {
        let declared = capabilities.map { "\"\($0)\"" }.joined(separator: ", ")
        return TestProject.minimal
            .manifest(
                adding: """
                    "capabilities": [\(declared)],
                    "backends": { "api": { "baseURL": "https://api.example.com/v1/", "route": "direct", "allowsSensitive": \(allowsSensitive) } },
                    "links": { "help": { "url": "https://help.example.com/articles/{articleID}", "params": { "articleID": "id" } } }
                    """
            )
            .with(
                "data/notes.namus.json",
                #"""
                {
                  "namus": "0.1", "kind": "data", "id": "notes",
                  "types": { "Receipt": { "count": "integer" } },
                  "endpoints": {
                    "save": { "backend": "api", "method": "POST", "path": ["notes"], "params": { "text": "string" },
                              "body": { "text": { "param": "text" } }, "response": "Receipt"\#(saveStatement) },
                    "list": { "backend": "api", "method": "GET", "path": ["notes"], "response": "list<Receipt>" }
                  },
                  "sources": { "notes": { "endpoint": "list" } }
                }
                """#
            )
    }

    /// A button running `actions` on tap.
    func button(_ actions: String) -> String {
        #"{ "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": \#(actions) } }"#
    }

    /// A send of `value` as the note's text.
    func save(_ value: String) -> String {
        #"[ { "do": "api.send", "endpoint": "notes.save", "with": { "text": \#(value) } } ]"#
    }

    // MARK: Capabilities

    @Test func aSendOnATapIsValid() throws {
        try project().home(body: button(save(#""hello""#))).validate()
    }

    @Test func aCapabilityUsedIsDeclared() {
        let project = project(capabilities: []).home(body: button(save(#""hello""#)))
        #expect(project.errors() == [.capabilityNotDeclared])
    }

    @Test func aMisspeltActionOfTheLanguageNamesTheOneMeant() throws {
        let set = #"[ { "do": "state.sett", "path": "screen.copy", "value": "x" } ]"#
        let diagnostics = project().home(body: button(set)).diagnostics().filter { $0.severity == .error }
        #expect(diagnostics.map(\.code) == [.notOneOf])
        let diagnostic = try #require(diagnostics.first)
        #expect(diagnostic.pointer.description.hasSuffix("/do"))
        #expect(diagnostic.candidates.first == "state.set")
        #expect(diagnostic.message.contains("Did you mean state.set?"))
    }

    @Test func anUnknownNameComesWithTheNamesNearestIt() throws {
        let push = #"[ { "do": "navigate.push", "screen": "hme" } ]"#
        let errors = project().home(body: button(push)).diagnostics().filter { $0.severity == .error }
        let diagnostic = try #require(errors.first)
        #expect(diagnostic.code == .unknownScreen)
        #expect(diagnostic.candidates == ["home", "camera"])
        #expect(diagnostic.message.hasSuffix("Did you mean home?"))
    }

    @Test func aCapabilityDeclaredIsRegistered() {
        let project = project(capabilities: ["api.send", "payment.charge"]).home(body: button(save(#""hello""#)))
        #expect(project.errors() == [.capabilityNotRegistered])
    }

    @Test func aCapabilityDeclaredAndUnusedIsAWarning() {
        let project = project(capabilities: ["api.send", "purchase.buy"]).home(body: button(save(#""hello""#)))
        #expect(project.warnings() == [.capabilityUnused])
    }

    @Test func aCapabilityThatNeedsAPersonsActionDoesntRunOnAppear() {
        let project = project().home(
            extra: #""on": { "appear": \#(save(#""hello""#)) },"#,
            body: #"{ "type": "Spacer" }"#
        )
        #expect(project.errors() == [.userActionRequired])
    }

    @Test func aNamedListRunFromAppearIsntAPersonsAction() {
        let extra = #"""
        "actions": { "first": [ { "do": "run", "actions": "second" } ], "second": \#(save(#""hello""#)) },
        "on": { "appear": [ { "do": "run", "actions": "first" } ] },
        """#
        #expect(project().home(extra: extra, body: #"{ "type": "Spacer" }"#).errors() == [.userActionRequired])
    }

    @Test func aCapabilityRegisteredForAnyEventRunsOnAppear() throws {
        let project = TestProject.minimal
            .manifest(adding: #""capabilities": ["conversation.markRead"]"#)
            .home(
                extra:
                    #""on": { "appear": [ { "do": "conversation.markRead", "with": { "conversationID": "c1" } } ] },"#,
                body: #"{ "type": "Spacer" }"#
            )
        try project.validate()
    }

    @Test func aCapabilitysArgumentsFitItsParameters() {
        let project = TestProject.minimal
            .manifest(adding: #""capabilities": ["purchase.buy"]"#)
        #expect(
            project.home(body: button(#"[ { "do": "purchase.buy", "with": { "sku": "p1" } } ]"#)).errors() == [
                .parameterMismatch
            ]
        )
        #expect(
            project.home(body: button(#"[ { "do": "purchase.buy", "with": { "productID": 3 } } ]"#)).errors() == [
                .typeMismatch
            ]
        )
    }

    /// A send that writes its response's count, and whether it failed offline, into state that isn't sensitive.
    static let sendAndKeep = #"""
        [ { "do": "api.send", "endpoint": "notes.save", "with": { "text": "hello" },
            "then": [ { "do": "state.set", "path": "screen.count", "value": { "=": "result.count" } } ],
            "catch": [ { "do": "state.set", "path": "screen.failed", "value": { "=": "error.kind == 'offline'" } } ] } ]
        """#

    static let countAndFailure =
        #""state": { "count": { "type": "integer", "initial": 0 }, "failed": { "type": "bool", "initial": false } },"#

    @Test func thenReadsTheResultAndCatchReadsTheError() throws {
        let plain = project(saveStatement: #", "sensitive": false"#)
        try plain.home(extra: Self.countAndFailure, body: button(Self.sendAndKeep)).validate()
    }

    /// An endpoint that doesn't say its response holds only what was sent gives a response treated as personal data,
    /// even to a request that sent nothing personal: the check fails closed.
    @Test func aResponseWhoseEndpointDoesntSayItsPlainIsSensitive() {
        let unstated = project().home(extra: Self.countAndFailure, body: button(Self.sendAndKeep))
        #expect(unstated.errors() == [.sensitiveFlow])
    }

    @Test func anEffectThatFinishesAtOnceHasNoThen() {
        let actions = #"[ { "do": "navigate.back", "then": [ { "do": "navigate.dismiss" } ] } ]"#
        #expect(project().home(body: button(actions)).errors() == [.unknownKey])
    }

    @Test func actionsNestAtMostFourDeep() {
        var actions = #"[ { "do": "navigate.back" } ]"#
        for _ in 0..<4 {
            actions =
                #"[ { "do": "api.send", "endpoint": "notes.save", "with": { "text": "x" }, "then": \#(actions) } ]"#
        }
        #expect(project().home(body: button(actions)).errors() == [.actionsTooDeep])
    }

    @Test func namedListsDontRunEachOtherInALoop() {
        let extra = #"""
            "actions": { "first": [ { "do": "run", "actions": "second" } ], "second": [ { "do": "run", "actions": "first" } ] },
            """#
        #expect(
            project().home(extra: extra, body: button(#"[ { "do": "run", "actions": "first" } ]"#)).errors() == [
                .runCycle
            ]
        )
    }

    @Test(arguments: [
        (#"[ { "do": "alert.show", "alert": "missing" } ]"#, Diagnostic.Code.unknownAlert),
        (#"[ { "do": "run", "actions": "missing" } ]"#, .unknownActionList),
        (#"[ { "do": "data.reload", "source": "missing" } ]"#, .unknownSource),
        (#"[ { "do": "theme.choose", "theme": "dark" } ]"#, .unknownTheme),
        (#"[ { "do": "navigate.tab", "tab": "home" } ]"#, .unknownTab),
        (#"[ { "do": "navigate.push", "screen": "missing" } ]"#, .unknownScreen),
        (#"[ { "do": "api.send", "endpoint": "notes.missing" } ]"#, .unknownEndpoint),
        (#"[ { "do": "link.open", "link": "missing" } ]"#, .unknownLink),
        (#"[ { "do": "state.set", "path": "screen.missing", "value": 1 } ]"#, .unknownState)
    ])
    func everyReferenceResolves(actions: String, code: Diagnostic.Code) {
        let project = project(capabilities: ["api.send", "link.open"]).home(body: button(actions))
        #expect(project.errors().contains(code))
    }

    @Test func loadMoreIsForASourceThatPages() {
        let extra = #""data": { "notes": { "source": "notes.notes" } },"#
        #expect(
            project().home(extra: extra, body: button(#"[ { "do": "data.loadMore", "source": "notes" } ]"#)).errors()
                == [.notOneOf]
        )
    }

    @Test func aWriteToStateIsHeldToItsDeclaration() {
        let state = #""state": { "quantity": { "type": "integer", "initial": 1, "range": [1, 5] } },"#
        let set = { (value: String) in #"[ { "do": "state.set", "path": "screen.quantity", "value": \#(value) } ]"# }
        #expect(project().home(extra: state, body: button(set("9"))).errors() == [.valueOutOfRange])
        #expect(project().home(extra: state, body: button(set(#""two""#))).errors() == [.typeMismatch])
        #expect(project().home(extra: state, body: button(set("2"))).errors().isEmpty)
    }

    // MARK: Sensitive values

    let draft = #""state": { "draft": { "type": "string", "initial": "", "sensitive": true } },"#

    @Test func aSensitiveValueIsntSentToABackendThatDoesntAllowIt() {
        #expect(
            project().home(extra: draft, body: button(save(#"{ "=": "screen.draft" }"#))).errors() == [.sensitiveFlow]
        )
    }

    @Test func aSensitiveValueIsSentToABackendThatAllowsIt() throws {
        try project(allowsSensitive: true).home(extra: draft, body: button(save(#"{ "=": "screen.draft" }"#)))
            .validate()
    }

    @Test func aSensitiveValueGoesToACapabilityOnlyThroughASensitiveParameter() throws {
        let send =
            #"[ { "do": "message.send", "with": { "conversationID": { "=": "screen.chatID" }, "text": { "=": "screen.draft" } } } ]"#
        let state = #"""
            "state": { "draft": { "type": "string", "initial": "", "sensitive": true }, "chatID": { "type": "id", "initial": "c1", "sensitive": true } },
            """#
        let project = TestProject.minimal.manifest(adding: #""capabilities": ["message.send"]"#)
        let diagnostics = project.home(extra: state, body: button(send)).diagnostics()
        #expect(diagnostics.map(\.code) == [.sensitiveFlow])
        #expect(diagnostics.first?.pointer.description.hasSuffix("/with/conversationID") == true)
    }

    @Test func aSensitiveValueIsntPutInALink() {
        let open = #"[ { "do": "link.open", "link": "help", "with": { "articleID": { "=": "screen.draft" } } } ]"#
        let draft = #""state": { "draft": { "type": "id", "initial": "a1", "sensitive": true } },"#
        #expect(
            project(capabilities: ["link.open"]).home(extra: draft, body: button(open)).errors() == [.sensitiveFlow]
        )
    }

    @Test func aSensitiveValueIsntWrittenToStateThatIsnt() {
        let state =
            #""state": { "draft": { "type": "string", "initial": "", "sensitive": true }, "copy": { "type": "string", "initial": "" } },"#
        let copy = #"[ { "do": "state.set", "path": "screen.copy", "value": { "=": "screen.draft" } } ]"#
        #expect(project().home(extra: state, body: button(copy)).errors() == [.sensitiveFlow])
    }

    @Test func sensitiveStateIsntKept() {
        let project = TestProject.minimal.manifest(
            adding: #""state": { "token": { "type": "string", "initial": "", "sensitive": true, "persist": true } }"#
        )
        #expect(project.errors() == [.sensitivePersisted])
    }

    @Test func onlyAppStateIsKept() {
        let state = #""state": { "count": { "type": "integer", "initial": 0, "persist": true } },"#
        #expect(TestProject.minimal.home(extra: state, body: #"{ "type": "Spacer" }"#).errors() == [.notOneOf])
    }

    @Test func aSensitiveValueIsFollowedThroughAScreensParameters() {
        let next = TestProject.screen(
            "next",
            extra: #""params": { "text": "string" },"#,
            body: button(save(#"{ "=": "params.text" }"#))
        )
        let push = #"[ { "do": "navigate.push", "screen": "next", "with": { "text": { "=": "screen.draft" } } } ]"#
        let project = project().with("screens/next.namus.json", next).home(extra: draft, body: button(push))
        let diagnostics = project.diagnostics().filter { $0.severity == .error }
        #expect(diagnostics.map(\.code) == [.sensitiveFlow])
        #expect(diagnostics.first?.file == "screens/next.namus.json")
    }

    @Test func aSensitiveValueIsntGivenToANativeScreenParameterThatDoesntTakeOne() {
        let push = #"[ { "do": "navigate.push", "screen": "camera", "with": { "purpose": { "=": "screen.draft" } } } ]"#
        #expect(project().home(extra: draft, body: button(push)).errors() == [.sensitiveFlow])
    }

    @Test func aSensitiveSourceIsntCachedOnDisk() {
        let data = #"""
            { "namus": "0.1", "kind": "data", "id": "chat",
              "sources": { "threads": { "provider": "messages.conversations", "sensitive": true, "cache": { "storage": "disk" } } } }
            """#
        #expect(TestProject.minimal.with("data/chat.namus.json", data).errors() == [.sensitivePersisted])
    }

    @Test func aTapOnARowASensitiveSearchChoseSendsTheRowsOwnValues() throws {
        let body = #"""
            { "type": "DataPhase", "props": { "data": "threads" }, "slots": { "loaded": { "type": "List", "children": [ {
              "type": "ForEach",
              "props": { "items": { "=": "filter(data.threads.value, search(it.title, screen.query))" }, "key": { "=": "item.id" } },
              "slots": { "content": { "type": "ListRow", "props": { "title": { "=": "item.title" } },
                "on": { "tap": [ { "do": "conversation.markRead", "with": { "conversationID": { "=": "item.id" } } } ] } } }
            } ] } } }
            """#
        let extra = #"""
        "state": { "query": { "type": "string", "initial": "", "sensitive": true } },
        "data": { "threads": { "source": "chat.threads" } },
        """#
        let project = TestProject.minimal
            .manifest(adding: #""capabilities": ["conversation.markRead"]"#)
            .with(
                "data/chat.namus.json",
                #"{ "namus": "0.1", "kind": "data", "id": "chat", "sources": { "threads": { "provider": "messages.conversations" } } }"#
            )
            .home(extra: extra, body: body)
        try project.validate()
    }
}

/// The names the language keeps for its own actions, in a manifest's `capabilities`.
extension ValidatorActionTests {
    /// The names the language keeps for itself: each action of its own that isn't a capability, and a name in each of
    /// the areas of its actions that it doesn't use, such as `state.other`.
    static let reservedNames: [String] = Action.builtInNames.subtracting(Capability.builtInNames.map(\.rawValue))
        .sorted() + Action.builtInAreas.sorted().map { "\($0).other" }

    /// The language's own capabilities, the only names it keeps that a manifest declares.
    static let languageCapabilities: [String] = Capability.builtInNames.map(\.rawValue).sorted()

    /// A manifest declares only capabilities: a name the language keeps for its own actions is reserved there, as it
    /// is to a kit, so the fix is never to register it.
    @Test(arguments: reservedNames)
    func aManifestDeclaresNoNameTheLanguageKeeps(_ name: String) throws {
        let diagnostics = project(capabilities: ["api.send", name]).home(body: button(save(#""hello""#))).diagnostics()
        let errors = diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == [.reservedName])
        let error = try #require(errors.first)
        #expect(error.pointer.description == "/capabilities/1")
        #expect(!error.message.contains("Register it"))
    }

    /// A manifest declares the language's own capabilities as it does any other.
    @Test(arguments: languageCapabilities)
    func aManifestDeclaresTheLanguagesOwnCapabilities(_ name: String) {
        let declared = name == "api.send" ? [name] : ["api.send", name]
        let project = project(capabilities: declared).home(body: button(save(#""hello""#)))
        #expect(project.errors().isEmpty)
    }
}

// swiftlint:enable line_length
