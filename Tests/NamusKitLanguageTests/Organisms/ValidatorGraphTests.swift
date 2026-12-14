import Foundation
import Testing
@testable import NamusKitLanguage

// Each JSON fixture stays on its line, so a case reads as the file a person would write.
// swiftlint:disable line_length

/// How a project's screens fit together: what reaches each screen, and how many nodes a screen holds with its
/// fragments inserted, counted without ever overflowing.
///
/// Each test has a minute: a walk that comes back exponential is a failure named after its test. The walks are
/// synchronous, so the limit can't stop one; Swift Testing records it against the test, and the run's own timeout ends
/// the process.
@Suite(.timeLimit(.minutes(1)))
struct ValidatorGraphTests {
    // MARK: Reaching screens

    /// The minimal project with a screen `item` only a deep link reaches.
    static let linkedOnly = TestProject.minimal
        .with("screens/item.namus.json", TestProject.screen("item", extra: #""params": { "itemID": "id" },"#, body: #"{ "type": "Spacer" }"#))
        .manifest(adding: #""deepLinks": [ { "pattern": "app://item/{itemID}", "screen": "item" } ]"#)

    @Test func aScreenOnlyADeepLinkReachesIsAWarningInEveryBuild() throws {
        for configuration in BuildConfiguration.allCases {
            let app = try Self.linkedOnly.validate(configuration: configuration)
            #expect(app.warnings.map(\.code) == [.unreachableScreen], "\(configuration)")
        }
    }

    @Test func aScreenNavigationReachesIsntWarnedAboutThoughALinkReachesItToo() throws {
        let push = #"{ "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ { "do": "navigate.push", "screen": "item", "with": { "itemID": { "=": "'i-1'" } } } ] } }"#
        let app = try Self.linkedOnly.home(body: push).validate()
        #expect(app.warnings.isEmpty)
    }

    // MARK: Counting nodes

    @Test func aScreenHoldsExactlyItsLimitOfNodes() throws {
        var limits = Limits.standard
        let body = #"{ "type": "VStack", "children": [ { "type": "Spacer" }, { "type": "Spacer" } ] }"#
        limits.nodesPerScreen = 3
        try TestProject.minimal.home(body: body).validate(limits: limits)
        limits.nodesPerScreen = 2
        #expect(TestProject.minimal.home(body: body).diagnostics(limits: limits).map(\.code) == [.tooManyNodes])
    }

    @Test func anAppHoldsExactlyItsLimitOfNodes() throws {
        var limits = Limits.standard
        let body = #"{ "type": "VStack", "children": [ { "type": "Spacer" }, { "type": "Spacer" } ] }"#
        limits.nodesPerApp = 3
        try TestProject.minimal.home(body: body).validate(limits: limits)
        limits.nodesPerApp = 2
        #expect(TestProject.minimal.home(body: body).diagnostics(limits: limits).map(\.code) == [.tooManyNodes])
    }

    /// A chain of `levels` fragments, each inserting the next 200 times: 200 to the power of `levels` nodes, far
    /// more than an integer holds.
    static func chain(levels: Int) -> TestProject {
        var project = TestProject.minimal
        for level in 0..<levels {
            let inserted = level + 1 < levels
                ? Array(repeating: #"{ "type": "Fragment", "props": { "fragment": "level\#(level + 1)" } }"#, count: 200).joined(separator: ", ")
                : #"{ "type": "Spacer" }"#
            project = project.with(
                "fragments/level\(level).namus.json",
                #"{ "namus": "0.1", "kind": "fragment", "id": "level\#(level)", "body": { "type": "VStack", "children": [ \#(inserted) ] } }"#
            )
        }
        return project.home(body: #"{ "type": "Fragment", "props": { "fragment": "level0" } }"#)
    }

    @Test func fragmentsInsertedIntoFragmentsCountWithoutOverflowing() {
        let diagnostics = Self.chain(levels: 12).diagnostics().filter { $0.severity == .error }
        #expect(Set(diagnostics.map(\.code)) == [.tooManyNodes, .fragmentTooDeep])
        let tooMany = diagnostics.filter { $0.code == .tooManyNodes }
        #expect(tooMany.allSatisfy { $0.message.contains("more than") })
    }

    /// The minimal project whose home screen inserts a fragment that inserts the next, `levels` fragments deep.
    static func nested(levels: Int) -> TestProject {
        var project = TestProject.minimal
        for level in 0..<levels {
            let body = level + 1 < levels ? #"{ "type": "Fragment", "props": { "fragment": "level\#(level + 1)" } }"# : #"{ "type": "Spacer" }"#
            project = project.with("fragments/level\(level).namus.json", #"{ "namus": "0.1", "kind": "fragment", "id": "level\#(level)", "body": \#(body) }"#)
        }
        return project.home(body: #"{ "type": "Fragment", "props": { "fragment": "level0" } }"#)
    }

    // MARK: Following what a node can reach

    /// A chain of `levels` fragments, each inserting the next twice: a search that entered a fragment once for each
    /// path to it would enter the last one 2^(levels - 1) times.
    static func doublingChain(levels: Int) -> TestProject {
        var project = TestProject.minimal
        for level in 0..<levels {
            let inner = level + 1 < levels
                ? Array(repeating: #"{ "type": "Fragment", "props": { "fragment": "level\#(level + 1)" } }"#, count: 2).joined(separator: ", ")
                : #"{ "type": "Spacer" }"#
            project = project.with(
                "fragments/level\(level).namus.json",
                #"{ "namus": "0.1", "kind": "fragment", "id": "level\#(level)", "body": { "type": "VStack", "children": [ \#(inner) ] } }"#
            )
        }
        return project
    }

    /// `project` with a remote setting `isEnabled`, which may only decide what's shown.
    static func withRemoteSetting(_ project: TestProject) -> TestProject {
        project
            .manifest(
                adding: #"""
                    "backends": { "api": { "baseURL": "https://api.example.com/v1/", "route": "direct" } },
                    "settings": "settings"
                    """#
            )
            .with(
                "data/remote.namus.json",
                #"{ "namus": "0.1", "kind": "data", "id": "remote", "endpoints": { "settings": { "backend": "api", "method": "GET", "path": ["settings"], "response": "string" } } }"#
            )
            .with(
                "settings.namus.json",
                #"""
                { "namus": "0.1", "kind": "settings", "id": "settings",
                  "values": { "isEnabled": { "type": "bool", "default": false, "remote": true } },
                  "remote": { "endpoint": "remote.settings", "signedBy": "XGHOI0vRkvsO7pRCfAVIkPHCerTFY-i88iyrbYUa7I0", "refresh": "PT6H" } }
                """#
            )
    }

    /// Whether a row a sensitive value decides runs actions on its own, and whether a remote value gates an effect,
    /// is found by following inserted fragments: each fragment is entered once, however many paths reach it, so a
    /// chain that doubles at each level is checked in time and reported only for what it is, too many nodes nested
    /// too deep.
    @Test func followingFragmentsEntersEachOnce() {
        let insert = #"{ "type": "Fragment", "props": { "fragment": "level0" } }"#
        let state = #""state": { "draft": { "type": "string", "initial": "", "sensitive": true }, "tags": { "type": "list<string>", "initial": [] } },"#
        let row = #"{ "type": "VStack", "children": [ { "type": "ForEach", "props": { "items": { "=": "filter(screen.tags, it == screen.draft)" }, "key": { "=": "item" } }, "slots": { "content": \#(insert) } } ] }"#
        let inRow = Self.doublingChain(levels: 48).home(extra: state, body: row)
        #expect(Set(inRow.errors()) == [.tooManyNodes, .fragmentTooDeep])

        let gated = #"{ "type": "Fragment", "if": { "=": "settings.isEnabled" }, "props": { "fragment": "level0" } }"#
        let behindAGate = Self.withRemoteSetting(Self.doublingChain(levels: 48)).home(body: gated)
        #expect(Set(behindAGate.errors()) == [.tooManyNodes, .fragmentTooDeep])
    }

    /// Whether a remote value gates an effect is found by following named lists and alerts too, each entered once:
    /// 32 lists that each run the next twice, and 16 alerts whose four buttons each show the next, end at once.
    @Test func followingNamedListsAndAlertsEntersEachOnce() throws {
        var lists = (0..<31).map { #""l\#($0)": [ { "do": "run", "actions": "l\#($0 + 1)" }, { "do": "run", "actions": "l\#($0 + 1)" } ]"# }
        lists.append(#""l31": [ { "do": "navigate.back" } ]"#)
        let button = { (action: String) in
            #"{ "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ { "if": { "=": "settings.isEnabled" }, \#(action) } ] } }"#
        }
        let runs = Self.withRemoteSetting(.minimal)
            .home(extra: #""actions": { \#(lists.joined(separator: ", ")) },"#, body: button(#""do": "run", "actions": "l0""#))
        try runs.validate()

        let alerts = (0..<16).map { index in
            let next = index + 1 < 16
                ? Array(repeating: #"{ "title": { "string": "home.title" }, "do": [ { "do": "alert.show", "alert": "a\#(index + 1)" } ] }"#, count: 4).joined(separator: ", ")
                : #"{ "title": { "string": "home.title" }, "role": "cancel" }"#
            return #""a\#(index)": { "title": { "string": "home.title" }, "buttons": [ \#(next) ] }"#
        }
        let shows = Self.withRemoteSetting(.minimal)
            .home(extra: #""alerts": { \#(alerts.joined(separator: ", ")) },"#, body: button(#""do": "alert.show", "alert": "a0""#))
        try shows.validate()
    }

    /// A chain of fragments as long as a project's files allow ends in a diagnostic, never in a crash, wherever it's
    /// inserted: counting its nodes, measuring its depth and searching it keep nothing on the thread's stack for
    /// each fragment they follow.
    @Test func aChainAsLongAsTheFilesAllowEndsInADiagnostic() {
        let levels = Limits.standard.files - 20
        #expect(Self.nested(levels: levels).errors() == [.fragmentTooDeep])

        let insert = #"{ "type": "Fragment", "props": { "fragment": "level0" } }"#
        let state = #""state": { "draft": { "type": "string", "initial": "", "sensitive": true }, "tags": { "type": "list<string>", "initial": [] } },"#
        let row = #"{ "type": "ForEach", "props": { "items": { "=": "filter(screen.tags, it == screen.draft)" }, "key": { "=": "item" } }, "slots": { "content": \#(insert) } }"#
        #expect(Self.nested(levels: levels).home(extra: state, body: row).errors() == [.fragmentTooDeep])

        let gated = #"{ "type": "Fragment", "if": { "=": "settings.isEnabled" }, "props": { "fragment": "level0" } }"#
        #expect(Self.withRemoteSetting(Self.nested(levels: levels)).home(body: gated).errors() == [.fragmentTooDeep])
    }

    @Test func fragmentsNestAtMostTheirLimit() throws {
        let limits = Limits.standard // the largest limits there are
        try Self.nested(levels: limits.fragmentDepth).validate(limits: limits)
        #expect(Self.nested(levels: limits.fragmentDepth + 1).diagnostics(limits: limits).map(\.code).contains(.fragmentTooDeep))
    }
}

// swiftlint:enable line_length
