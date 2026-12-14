import Foundation
import Testing
@testable import NamusKitLanguage

// Each JSON fixture stays on its line, so a case reads as the file a person would write.
// swiftlint:disable line_length

/// Data files, settings, links and navigation.
@Suite struct ValidatorDataTests {
    let backend = #""backends": { "api": { "baseURL": "https://api.example.com/v1/", "route": "direct" } }"#

    func data(_ members: String) -> String {
        #"{ "namus": "0.1", "kind": "data", "id": "shop", \#(members) }"#
    }

    // MARK: Data

    @Test func anEndpointsBackendIsDeclared() {
        let file = data(
            #""endpoints": { "list": { "backend": "store", "method": "GET", "path": ["items"], "response": "string" } }"#
        )
        #expect(TestProject.minimal.with("data/shop.namus.json", file).errors() == [.unknownBackend])
    }

    @Test func aPathParameterIsDeclaredAndAlwaysThere() {
        let undeclared = data(
            #""endpoints": { "item": { "backend": "api", "method": "GET", "path": ["items", { "param": "id" }], "response": "string" } }"#
        )
        let optional = data(
            #""endpoints": { "item": { "backend": "api", "method": "GET", "path": ["items", { "param": "id" }], "params": { "id": "id?" }, "response": "string" } }"#
        )
        let project = TestProject.minimal.manifest(adding: backend)
        #expect(project.with("data/shop.namus.json", undeclared).errors() == [.parameterMismatch])
        #expect(project.with("data/shop.namus.json", optional).errors() == [.typeMismatch])
    }

    @Test func aSourceReadsWithGet() {
        let file = data(
            #"""
            "endpoints": { "add": { "backend": "api", "method": "POST", "path": ["items"], "response": "string" } },
            "sources": { "items": { "endpoint": "add" } }
            """#
        )
        #expect(
            TestProject.minimal.manifest(adding: backend).with("data/shop.namus.json", file).errors() == [.notOneOf]
        )
    }

    @Test func aProviderIsRegistered() {
        let file = data(#""sources": { "items": { "provider": "shop.items" } }"#)
        #expect(TestProject.minimal.with("data/shop.namus.json", file).errors() == [.unknownProvider])
    }

    @Test func pagingIsForAProviderThatPages() {
        let file = data(#""sources": { "threads": { "provider": "messages.conversations", "pageSize": 20 } }"#)
        #expect(TestProject.minimal.with("data/shop.namus.json", file).errors() == [.notOneOf])
    }

    /// A time limit of no time has always passed, so a call to an endpoint with one would fail as it starts while its
    /// request might still reach the server. It's refused however it's written; any time longer than none is the
    /// app's to choose.
    @Test(arguments: ["PT0S", "PT0M", "P0D"])
    func anEndpointsTimeoutOfNoTimeIsRefused(timeout: String) throws {
        let file = { (timeout: String) in
            self.data(#""endpoints": { "list": { "backend": "api", "method": "GET", "path": ["items"], "response": "string", "timeout": "\#(timeout)" } }"#)
        }
        let project = TestProject.minimal.manifest(adding: backend)
        let refused = project.with("data/shop.namus.json", file(timeout)).diagnostics().filter { $0.severity == .error }
        #expect(refused.map { "\($0.code.number) \($0.file) \($0.pointer)" } == [
            "N0110 data/shop.namus.json /endpoints/list/timeout"
        ])
        try project.with("data/shop.namus.json", file("PT1S")).validate()
    }

    /// A value kept for no time is never fresh, so a cache whose `maxAge` is none keeps nothing. It's refused however
    /// it's written: a source that shouldn't keep its values leaves the cache out.
    @Test(arguments: ["PT0S", "PT0M", "P0D"])
    func aCachesMaxAgeOfNoTimeIsRefused(maxAge: String) throws {
        let file = { (maxAge: String) in
            self.data(#""endpoints": { "list": { "backend": "api", "method": "GET", "path": ["items"], "response": "string" } }, "sources": { "items": { "endpoint": "list", "cache": { "maxAge": "\#(maxAge)" } } }"#)
        }
        let project = TestProject.minimal.manifest(adding: backend)
        let refused = project.with("data/shop.namus.json", file(maxAge)).diagnostics().filter { $0.severity == .error }
        #expect(refused.map { "\($0.code.number) \($0.file) \($0.pointer)" } == [
            "N0110 data/shop.namus.json /sources/items/cache/maxAge"
        ])
        try project.with("data/shop.namus.json", file("PT1S")).validate()
    }

    @Test func aTypeIsDeclared() {
        let file = data(#""types": { "Item": { "id": "id", "owner": "Person" } }"#)
        #expect(TestProject.minimal.with("data/shop.namus.json", file).errors() == [.unknownType])
    }

    @Test func contentIsNeverText() {
        // `text` isn't in the grammar's list of types, so the reader refuses the type before the linker sees it.
        let file = data(#""types": { "Item": { "id": "id", "label": "text" } }"#)
        #expect(TestProject.minimal.with("data/shop.namus.json", file).errors() == [.notOneOf])
    }

    @Test func aTypeIsDeclaredOnce() {
        let other = #"{ "namus": "0.1", "kind": "data", "id": "more", "types": { "Item": { "id": "id" } } }"#
        let project = TestProject.minimal
            .with("data/shop.namus.json", data(#""types": { "Item": { "id": "id" } }"#))
            .with("data/more.namus.json", other)
        #expect(project.errors() == [.duplicateName])
    }

    @Test func aTypeDoesntTakeARegisteredName() {
        let file = data(#""types": { "MessageRow": { "id": "id" } }"#)
        #expect(TestProject.minimal.with("data/shop.namus.json", file).errors() == [.duplicateName])
    }

    @Test func bundledContentFitsItsType() throws {
        let file = data(
            #""types": { "Line": { "name": "string", "number": "string" } }, "sources": { "lines": { "static": "lines.json", "staticType": "list<Line>" } }"#
        )
        let project = TestProject.minimal.with("data/shop.namus.json", file)
        let good = #"[ { "name": "Help", "number": "1800" } ]"#
        let app = try project.with("data/lines.json", good).validate()
        #expect(
            app.bundledContent(of: "shop.lines")
                == .list([.record(["name": .string("Help"), "number": .string("1800")])])
        )
        #expect(project.with("data/lines.json", #"[ { "name": "Help" } ]"#).errors() == [.contentMismatch])
        #expect(project.errors() == [.unknownSource])
    }

    @Test func bundledContentNoSourceReadsIsAWarning() {
        #expect(TestProject.minimal.with("data/lines.json", "[]").warnings() == [.unexpectedFile])
    }

    // MARK: Settings

    func settings(_ values: String, remote: String = "") -> TestProject {
        TestProject.minimal
            .manifest(adding: backend + #", "settings": "settings""#)
            .with("data/shop.namus.json", data(#"""
            "endpoints": {
              "settings": { "backend": "api", "method": "GET", "path": ["settings"], "response": "string" },
              "post": { "backend": "api", "method": "POST", "path": ["settings"], "response": "string" }
            }
            """#))
            .with("settings.namus.json", #"""
            { "namus": "0.1", "kind": "settings", "id": "settings", "values": { \#(values) } \#(remote) }
            """#)
    }

    let key = "XGHOI0vRkvsO7pRCfAVIkPHCerTFY-i88iyrbYUa7I0"

    @Test func aSettingsDefaultIsInItsBounds() {
        #expect(
            settings(#""limit": { "type": "integer", "default": 50, "range": [1, 20] }"#).errors() == [.valueOutOfRange]
        )
        #expect(
            settings(#""style": { "type": "string", "default": "loud", "choices": ["quiet", "plain"] }"#).errors() == [
                .valueOutOfRange
            ]
        )
        #expect(settings(#""flag": { "type": "bool", "default": 3 }"#).errors() == [.typeMismatch])
        #expect(settings(#""flag": { "type": "bool", "default": true, "range": [0, 1] }"#).errors() == [.invalidFormat])
    }

    @Test func aRemoteSettingNeedsTheSignedEndpoint() {
        #expect(settings(#""limit": { "type": "integer", "default": 5, "remote": true }"#).errors() == [.missingKey])
    }

    @Test func remoteSettingsAreReadWithGetAndSignedByAKey() throws {
        let value = #""limit": { "type": "integer", "default": 5, "remote": true }"#
        let remote = { (endpoint: String, key: String) in
            #", "remote": { "endpoint": "\#(endpoint)", "signedBy": "\#(key)", "refresh": "PT1H" }"#
        }
        try settings(value, remote: remote("shop.settings", key)).validate()
        #expect(settings(value, remote: remote("shop.post", key)).errors() == [.invalidSettingsEndpoint])
        #expect(settings(value, remote: remote("shop.missing", key)).errors() == [.unknownEndpoint])
        // 43 characters whose last one leaves bits over, so they aren't 32 bytes of canonical base64url.
        let notAKey = String(repeating: "A", count: 42) + "B"
        #expect(settings(value, remote: remote("shop.settings", notAKey)).errors() == [.invalidFormat])
    }

    /// Settings asked to be fetched again after no time would send every device to the backend without pause, so a
    /// refresh of no time is refused, however it's written; any time longer than none is the app's to choose.
    @Test(arguments: ["PT0S", "PT0M", "P0D"])
    func aRefreshOfNoTimeIsRefused(refresh: String) throws {
        let value = #""limit": { "type": "integer", "default": 5, "remote": true }"#
        let remote = { (refresh: String) in
            #", "remote": { "endpoint": "shop.settings", "signedBy": "\#(self.key)", "refresh": "\#(refresh)" }"#
        }
        let refused = settings(value, remote: remote(refresh)).diagnostics().filter { $0.severity == .error }
        #expect(refused.map { "\($0.code.number) \($0.file) \($0.pointer)" } == [
            "N0110 settings.namus.json /remote/refresh"
        ])
        try settings(value, remote: remote("PT1S")).validate()
    }

    @Test func validatedSettingsGiveTheirDefaults() throws {
        let app = try settings(
            #""limit": { "type": "integer", "default": 5 }, "title": { "type": "string", "default": "Hi" }"#
        ).validate()
        #expect(app.settingsDefaults == ["limit": .integer(5), "title": .string("Hi")])
    }

    // MARK: Links

    @Test func aLinksParametersAreTheNamesInItsAddress() {
        let link = { (params: String) in
            #""links": { "help": { "url": "https://help.example.com/articles/{articleID}", "params": { \#(params) } } }"#
        }
        #expect(TestProject.minimal.manifest(adding: link(#""articleID": "id""#)).errors().isEmpty)
        #expect(TestProject.minimal.manifest(adding: link(#""topic": "id""#)).errors() == [.parameterMismatch])
        #expect(TestProject.minimal.manifest(adding: link("")).errors() == [.parameterMismatch])
    }

    @Test func aDeepLinkCoversTheScreensRequiredParameters() {
        let next = TestProject.screen(
            "item",
            extra: #""params": { "itemID": "id", "note": "string?" },"#,
            body: #"{ "type": "Spacer" }"#
        )
        let link = { (pattern: String) in #""deepLinks": [ { "pattern": "\#(pattern)", "screen": "item" } ]"# }
        let project = TestProject.minimal.with("screens/item.namus.json", next)
        #expect(project.manifest(adding: link("app://item/{itemID}")).errors().isEmpty)
        #expect(project.manifest(adding: link("app://item")).errors() == [.deepLinkParameters])
        #expect(project.manifest(adding: link("app://item/{other}")).errors() == [.deepLinkParameters])
    }

    // MARK: Navigation

    @Test func aScreenNothingReachesIsAnErrorInReleaseAndAWarningInDebug() throws {
        let project = TestProject.minimal.with(
            "screens/lost.namus.json",
            TestProject.screen("lost", body: #"{ "type": "Spacer" }"#)
        )
        #expect(project.errors(configuration: .release) == [.unreachableScreen])
        let app = try project.validate(configuration: .debug)
        #expect(app.warnings.map(\.code) == [.unreachableScreen])
    }

    @Test func aScreenReachedThroughAFragmentIsReachable() throws {
        let fragment = #"""
            { "namus": "0.1", "kind": "fragment", "id": "more",
              "body": { "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ { "do": "navigate.push", "screen": "lost" } ] } } }
            """#
        let project = TestProject.minimal
            .with("screens/lost.namus.json", TestProject.screen("lost", body: #"{ "type": "Spacer" }"#))
            .with("fragments/more.namus.json", fragment)
            .home(body: #"{ "type": "Fragment", "props": { "fragment": "more" } }"#)
        try project.validate()
    }

    @Test func navigationPassesAScreensParameters() {
        let next = TestProject.screen("item", extra: #""params": { "itemID": "id" },"#, body: #"{ "type": "Spacer" }"#)
        let push = { (with: String) in
            #"{ "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ { "do": "navigate.push", "screen": "item", "with": { \#(with) } } ] } }"#
        }
        let project = TestProject.minimal.with("screens/item.namus.json", next)
        #expect(project.home(body: push(#""itemID": "a1""#)).errors().isEmpty)
        #expect(project.home(body: push("")).errors() == [.parameterMismatch])
        #expect(project.home(body: push(#""itemID": "a1", "extra": 1"#)).errors() == [.parameterMismatch])
    }

    @Test func aValidatedAppGivesItsSourcesAndInitialState() throws {
        let file = data(#"""
        "types": { "Item": { "id": "id" } },
        "endpoints": { "items": { "backend": "api", "method": "GET", "path": ["items"], "response": "list<Item>" } },
        "sources": { "items": { "endpoint": "items" } }
        """#)
        let app = try TestProject.minimal
            .manifest(adding: backend + #", "state": { "count": { "type": "integer", "initial": 2 } }"#)
            .with("data/shop.namus.json", file)
            .validate()
        #expect(app.endpoint(named: "shop.items")?.method == .get)
        #expect(app.source(named: "shop.items") != nil)
        #expect(app.source(named: "shop") == nil)
        #expect(app.records["Item"] != nil)
        let count = try #require(app.manifest.state["count"])
        #expect(app.initialValue(of: count) == .integer(2))
    }
}
// swiftlint:enable line_length
