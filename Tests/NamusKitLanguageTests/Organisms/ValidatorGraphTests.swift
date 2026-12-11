import Foundation
import Testing
@testable import NamusKitLanguage

// Each JSON fixture stays on its line, so a case reads as the file a person would write.
// swiftlint:disable line_length

/// How a project's screens fit together: what reaches each screen, and how many nodes a screen holds with its
/// fragments inserted, counted without ever overflowing.
@Suite struct ValidatorGraphTests {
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

    @Test func fragmentsNestAtMostTheirLimit() throws {
        var limits = Limits.standard
        limits.nodesPerScreen = .max
        limits.nodesPerApp = .max // the largest limits still count without overflowing
        try Self.nested(levels: limits.fragmentDepth).validate(limits: limits)
        #expect(Self.nested(levels: limits.fragmentDepth + 1).diagnostics(limits: limits).map(\.code).contains(.fragmentTooDeep))
    }
}

// swiftlint:enable line_length
