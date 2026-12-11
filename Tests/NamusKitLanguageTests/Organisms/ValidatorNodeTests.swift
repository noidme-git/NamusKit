import Foundation
import Testing
@testable import NamusKitLanguage

// Each JSON fixture stays on its line, so a case reads as the file a person would write.
// swiftlint:disable line_length

/// Nodes against their components' schemas, formulas against what they read, and bindings against state.
@Suite struct ValidatorNodeTests {
    let project = TestProject.minimal

    @Test func anUnknownComponentIsRefused() {
        #expect(project.home(body: #"{ "type": "Carousel" }"#).errors() == [.unknownComponent])
    }

    @Test func anUnknownPropertyIsRefused() {
        let body = #"{ "type": "Text", "props": { "text": { "string": "home.title" }, "colour": "red" } }"#
        #expect(project.home(body: body).errors() == [.unknownProperty])
    }

    @Test func aMissingRequiredPropertyIsRefused() {
        #expect(project.home(body: #"{ "type": "Text" }"#).errors() == [.missingProperty])
    }

    @Test(arguments: [
        #"{ "type": "Text", "props": { "text": "Hello" } }"#,
        #"{ "type": "Text", "props": { "text": { "=": "'Hello'" } } }"#
    ])
    func textTakesWords(body: String) {
        #expect(project.home(body: body).errors() == [.textNeedsWords])
    }

    @Test func textTakesAStringFormulaAndUntranslatedWords() throws {
        let body = #"""
        { "type": "VStack", "children": [
          { "type": "Text", "props": { "text": { "verbatim": "ACME" } } },
          { "type": "Text", "props": { "text": { "=": "params.name" } } }
        ] }
        """#
        try project.home(extra: #""params": { "name": "string" },"#, body: body).validate()
    }

    @Test func aConstantPropertyTakesALiteral() {
        let body =
            #"{ "type": "Text", "props": { "text": { "string": "home.title" }, "role": { "=": "params.role" } } }"#
        #expect(project.home(extra: #""params": { "role": "string" },"#, body: body).errors() == [.constantRequired])
    }

    @Test func aLiteralFitsItsPropertysType() {
        let body = #"{ "type": "Badge", "props": { "count": "three" } }"#
        #expect(project.home(body: body).errors() == [.typeMismatch])
    }

    @Test func aFormulaFitsItsPropertysType() {
        let body = #"{ "type": "Badge", "props": { "count": { "=": "params.name" } } }"#
        #expect(project.home(extra: #""params": { "name": "string" },"#, body: body).errors() == [.typeMismatch])
    }

    @Test func aFormulaReadsOnlyItsScopes() {
        let body = #"{ "type": "Badge", "props": { "count": { "=": "window.count" } } }"#
        #expect(project.home(body: body).errors() == [.unknownName])
    }

    // MARK: Narrowing

    @Test func aMissingValueIsUsedOnlyWhereItsProven() {
        let body = #"{ "type": "Text", "props": { "text": { "=": "params.name" } } }"#
        #expect(project.home(extra: #""params": { "name": "string?" },"#, body: body).errors() == [.optionalNotProven])
    }

    @Test func anIfProvesAValuePresentForTheNodeAndWhatItHolds() throws {
        let body = #"""
        { "type": "VStack", "if": { "=": "params.name != null" }, "children": [
          { "type": "Text", "props": { "text": { "=": "params.name" } } }
        ] }
        """#
        try project.home(extra: #""params": { "name": "string?" },"#, body: body).validate()
    }

    @Test func aFactAboutAnElementDoesntHoldForTheOneANestedForEachNamesTheSame() throws {
        let project = TestProject.minimal.with(
            "data/rows.namus.json",
            #"{ "namus": "0.1", "kind": "data", "id": "rows", "types": { "Row": { "id": "id", "note": "string?" } } }"#
        )
        let state = #""state": { "rows": { "type": "list<Row>", "initial": [] } },"#
        let forEach = { (content: String) in
            #"{ "type": "ForEach", "props": { "items": { "=": "screen.rows" }, "key": { "=": "item.id" } }, "slots": { "content": \#(content) } }"#
        }
        let note = #"{ "type": "Text", "props": { "text": { "=": "item.note" } } }"#
        let proven = { (content: String) in
            forEach(#"{ "type": "VStack", "if": { "=": "item.note != null" }, "children": [ \#(content) ] }"#)
        }
        try project.home(extra: state, body: proven(note)).validate()
        // The inner item is another row, whose note nothing proved present.
        #expect(project.home(extra: state, body: proven(forEach(note))).errors() == [.optionalNotProven])
    }

    @Test func aFallbackLetsARequiredPropertyBeMissing() throws {
        let body = #"""
        { "type": "Text", "props": { "text": { "=": "params.name" } }, "fallback": { "type": "Spacer" } }
        """#
        try project.home(extra: #""params": { "name": "string?" },"#, body: body).validate()
    }

    @Test func aFallbackGivesAMissingValue() throws {
        let body = #"{ "type": "Text", "props": { "text": { "=": "params.name ?? params.other" } } }"#
        try project.home(extra: #""params": { "name": "string?", "other": "string" },"#, body: body).validate()
    }

    // MARK: Bindings

    @Test func aBindingIsToDeclaredStateOfTheSameType() {
        let toggle = { (path: String) in
            #"{ "type": "Toggle", "props": { "title": { "string": "home.title" }, "isOn": { "bind": "\#(path)" } } }"#
        }
        let state =
            #""state": { "count": { "type": "integer", "initial": 0 }, "isOn": { "type": "bool", "initial": false } },"#
        #expect(project.home(extra: state, body: toggle("screen.count")).errors() == [.typeMismatch])
        #expect(project.home(extra: state, body: toggle("screen.missing")).errors() == [.unknownState])
        #expect(project.home(extra: state, body: toggle("screen.isOn")).errors().isEmpty)
    }

    @Test func aBindingPropertyTakesABinding() {
        let body = #"{ "type": "Toggle", "props": { "title": { "string": "home.title" }, "isOn": true } }"#
        #expect(project.home(body: body).errors() == [.bindingRequired])
    }

    @Test func aValuePropertyTakesNoBinding() {
        let body = #"{ "type": "Badge", "props": { "count": { "bind": "screen.count" } } }"#
        let state = #""state": { "count": { "type": "integer", "initial": 0 } },"#
        #expect(project.home(extra: state, body: body).errors() == [.bindingNotWritable])
    }

    // MARK: Structure

    @Test func onlyAContainerTakesChildren() {
        let body = #"{ "type": "Spacer", "children": [ { "type": "Spacer" } ] }"#
        #expect(project.home(body: body).errors() == [.childrenNotAllowed])
    }

    @Test func aSlotIsOneTheComponentHas() {
        let body =
            #"{ "type": "ListRow", "props": { "title": { "string": "home.title" } }, "slots": { "badge": { "type": "Spacer" } } }"#
        #expect(project.home(body: body).errors() == [.unknownSlot])
    }

    @Test func aRequiredSlotIsFilled() {
        let body = #"{ "type": "ForEach", "props": { "items": { "=": "params.ids" }, "key": { "=": "item" } } }"#
        #expect(project.home(extra: #""params": { "ids": "list<id>" },"#, body: body).errors() == [.missingSlot])
    }

    @Test func onlyAControlTakesATap() {
        let body = #"{ "type": "VStack", "on": { "tap": [ { "do": "navigate.back" } ] } }"#
        #expect(project.home(body: body).errors() == [.unknownEvent])
    }

    @Test func nodeIDsAreUniqueInAFile() {
        let body =
            #"{ "type": "VStack", "children": [ { "type": "Spacer", "id": "gap" }, { "type": "Spacer", "id": "gap" } ] }"#
        #expect(project.home(body: body).errors() == [.duplicateNodeID])
    }

    @Test func aControlHasANameForVoiceOver() {
        #expect(
            project.home(body: #"{ "type": "Icon", "props": { "systemImage": "cart" } }"#).errors() == [
                .missingAccessibleName
            ]
        )
        let hidden = #"{ "type": "Icon", "props": { "systemImage": "cart" }, "a11y": { "hidden": true } }"#
        #expect(project.home(body: hidden).errors().isEmpty)
        let labelled =
            #"{ "type": "Icon", "props": { "systemImage": "cart" }, "a11y": { "label": { "string": "home.title" } } }"#
        #expect(project.home(body: labelled).errors().isEmpty)
    }

    @Test func aScreenWithNoHeaderIsAWarning() {
        let screen =
            #"{ "namus": "0.1", "kind": "screen", "id": "home", "body": { "type": "Text", "props": { "text": { "string": "home.title" } } } }"#
        #expect(project.with("screens/home.namus.json", screen).warnings() == [.missingHeader])
    }

    @Test func aSurfaceFormulaGivesARole() throws {
        let body =
            #"{ "type": "VStack", "modifiers": { "surface": { "=": "params.isMine ? 'outgoingBubble' : 'incomingBubble'" } } }"#
        try project.home(extra: #""params": { "isMine": "bool" },"#, body: body).validate()
        let wrong =
            #"{ "type": "VStack", "modifiers": { "surface": { "=": "params.isMine ? 'outgoingBubble' : 'purple'" } } }"#
        #expect(project.home(extra: #""params": { "isMine": "bool" },"#, body: wrong).errors() == [.typeMismatch])
    }

    @Test func aFlagIsABoolean() {
        let body = #"{ "type": "VStack", "modifiers": { "disabled": { "=": "params.count" } } }"#
        #expect(project.home(extra: #""params": { "count": "integer" },"#, body: body).errors() == [.typeMismatch])
    }

    // MARK: Built-in nodes

    @Test func forEachBindsTheElementAndItsIndex() throws {
        let body = #"""
        { "type": "List", "children": [ {
          "type": "ForEach",
          "props": { "items": { "=": "params.names" }, "key": { "=": "index" }, "as": "name" },
          "slots": { "content": { "type": "Text", "props": { "text": { "=": "name" } } } }
        } ] }
        """#
        try project.home(extra: #""params": { "names": "list<string>" },"#, body: body).validate()
    }

    @Test func forEachTakesAList() {
        let body = #"""
        { "type": "ForEach", "props": { "items": { "=": "params.name" }, "key": { "=": "index" } },
          "slots": { "content": { "type": "Spacer" } } }
        """#
        #expect(project.home(extra: #""params": { "name": "string" },"#, body: body).errors() == [.typeMismatch])
    }

    @Test(arguments: ["app", "params", "index", "it", "null"])
    func forEachsElementNameIsntAFixedRoot(name: String) {
        let body = #"""
            { "type": "ForEach", "props": { "items": { "=": "params.names" }, "key": { "=": "index" }, "as": "\#(name)" },
              "slots": { "content": { "type": "Spacer" } } }
            """#
        #expect(
            project.home(extra: #""params": { "names": "list<string>" },"#, body: body).errors().contains(
                .invalidFormat
            )
        )
    }

    @Test func dataPhaseNamesOneOfTheScreensSources() {
        let body =
            #"{ "type": "DataPhase", "props": { "data": "products" }, "slots": { "loaded": { "type": "Spacer" } } }"#
        #expect(project.home(body: body).errors() == [.unknownSource])
    }

    @Test func aFragmentsArgumentIsALiteralOrAFormula() {
        let fragment = #"""
        { "namus": "0.1", "kind": "fragment", "id": "nameLabel", "params": { "name": "string" },
          "body": { "type": "Text", "props": { "text": { "=": "params.name" } } } }
        """#
        let body = #"{ "type": "Fragment", "props": { "fragment": "nameLabel", "name": { "verbatim": "ACME" } } }"#
        #expect(
            project.with("fragments/nameLabel.namus.json", fragment).home(body: body).errors().contains(.typeMismatch)
        )
    }

    @Test func aFragmentsParametersAreChecked() {
        let fragment = #"""
        { "namus": "0.1", "kind": "fragment", "id": "nameLabel", "params": { "name": "string" },
          "body": { "type": "Text", "props": { "text": { "=": "params.name" } } } }
        """#
        let base = project.with("fragments/nameLabel.namus.json", fragment)
        #expect(
            base.home(body: #"{ "type": "Fragment", "props": { "fragment": "nameLabel" } }"#).errors() == [
                .parameterMismatch
            ]
        )
        #expect(
            base.home(body: #"{ "type": "Fragment", "props": { "fragment": "nameLabel", "name": 3 } }"#).errors() == [
                .typeMismatch
            ]
        )
        #expect(
            base.home(body: #"{ "type": "Fragment", "props": { "fragment": "nameLabel", "name": "Asha" } }"#).errors()
                .isEmpty
        )
        #expect(
            base.home(body: #"{ "type": "Fragment", "props": { "fragment": "missing" } }"#).errors() == [
                .unknownFragment
            ]
        )
    }

    @Test func fragmentsDontInsertThemselves() {
        let fragment = { (id: String, inserts: String) in
            #"{ "namus": "0.1", "kind": "fragment", "id": "\#(id)", "body": { "type": "Fragment", "props": { "fragment": "\#(inserts)" } } }"#
        }
        let project = project
            .with("fragments/first.namus.json", fragment("first", "second"))
            .with("fragments/second.namus.json", fragment("second", "first"))
            .home(body: #"{ "type": "Fragment", "props": { "fragment": "first" } }"#)
        #expect(project.errors().contains(.fragmentCycle))
    }

    @Test func aScreenHasAtMostTheNodesTheLimitAllows() throws {
        var limits = Limits.standard
        limits.nodesPerScreen = 2
        let body = #"{ "type": "VStack", "children": [ { "type": "Spacer" }, { "type": "Spacer" } ] }"#
        let diagnostics = project.home(body: body).diagnostics(limits: limits)
        #expect(diagnostics.map(\.code) == [.tooManyNodes])
    }

    @Test func fragmentsCountOnceForEachTimeTheyreInserted() throws {
        let fragment =
            #"{ "namus": "0.1", "kind": "fragment", "id": "pair", "body": { "type": "HStack", "children": [ { "type": "Spacer" }, { "type": "Spacer" } ] } }"#
        let body =
            #"{ "type": "VStack", "children": [ { "type": "Fragment", "props": { "fragment": "pair" } }, { "type": "Fragment", "props": { "fragment": "pair" } } ] }"#
        let app = try project.with("fragments/pair.namus.json", fragment).home(body: body).validate()
        #expect(app.nodeCount == 9)
    }
}
// swiftlint:enable line_length
