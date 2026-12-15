import Foundation
import Testing
@testable import NamusCheck

/// The cases a vocabulary adds to a built-in enumeration (spec 8.5.1): roles to `SurfaceRole` and permissions to
/// `Permission`, and nothing to any other. IR 0.1 carries only the cases 8.12 lists.
struct AddedCasesTests {
    @Test func theVocabularyOfTheVectorsAddsTheRoleTileAndThePermissionCalendar() {
        #expect(Vocabulary.conformance.cases(of: .surfaceRole) == BuiltInEnumeration.surfaceRole.cases + ["tile"])
        #expect(Vocabulary.conformance.cases(of: .permission) == BuiltInEnumeration.permission.cases + ["calendar"])
    }

    /// A permission a vocabulary adds is one that a capability it registers asks for (0.1 §13), so it is read from
    /// the capabilities, once, and a capability that asks for a built-in permission adds nothing.
    @Test func aPermissionIsAddedByTheCapabilityThatAsksForIt() {
        let health = Vocabulary(capabilities: [
            Vocabulary.Capability("scanner.read", permission: "camera"),
            Vocabulary.Capability("health.read", permission: "health"),
            Vocabulary.Capability("health.write", permission: "health"),
            Vocabulary.Capability("notes.save")
        ])
        #expect(health.cases(of: .permission) == BuiltInEnumeration.permission.cases + ["health"])
        #expect(Vocabulary().cases(of: .permission) == BuiltInEnumeration.permission.cases)
    }

    @Test func noOtherBuiltInEnumerationTakesAnAddedCase() {
        var vocabulary = Vocabulary.conformance
        vocabulary.surfaceRoles = ["tile", "poster"]
        for enumeration in BuiltInEnumeration.allCases where enumeration != .surfaceRole && enumeration != .permission {
            #expect(vocabulary.cases(of: enumeration) == enumeration.cases)
        }
    }

    /// The language builds in no product's roles (P9): `SurfaceRole` holds the nine of 8.5.1.
    @Test func surfaceRoleHoldsTheNineRolesOfTheLanguage() {
        #expect(BuiltInEnumeration.surfaceRole.cases == [
            "background", "card", "field", "chip", "bar", "floatingControl", "sheet", "menu", "overlayOnMedia"
        ])
    }

    /// IR 0.1 carries the roles of the 0.1 schema's `surfaceRole` (8.12): the nine, `outgoingBubble` and
    /// `incomingBubble`. The list is held to the schema, so the two can never differ.
    @Test func theRolesIR01CarriesAreThoseOfThe01Schema() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<6 { url.deleteLastPathComponent() }
        let data = try Data(contentsOf: url.appending(path: "docs/namus/schema/common.schema.json"))
        let schema = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let definitions = try #require(schema["$defs"] as? [String: Any])
        let role = try #require(definitions["surfaceRole"] as? [String: Any])
        let roles = try #require(role["enum"] as? [String])
        #expect(BuiltInEnumeration.surfaceRole.casesIRCarries == Set(roles))
        #expect(BuiltInEnumeration.permission.casesIRCarries == Set(BuiltInEnumeration.permission.cases))
    }
}
