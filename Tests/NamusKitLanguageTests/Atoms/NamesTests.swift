import Foundation
import Testing
@testable import NamusKitLanguage

/// The names a project is written with: each grammar, with the names it takes and the ones it refuses.
@Suite struct NamesTests {
    @Test(arguments: ["a", "productID", "item2", String(repeating: "a", count: 48)])
    func anIdentifierIsLowerCamelCase(text: String) {
        #expect(Identifier(rawValue: text) != nil)
    }

    @Test(arguments: [
        "", "Product", "product_id", "product-id", "2nd", "prodüct", "a b", String(repeating: "a", count: 49)
    ])
    func anIdentifierRefusesEverythingElse(text: String) {
        #expect(Identifier(rawValue: text) == nil)
    }

    @Test func aQualifiedNameHasOneToFourParts() {
        #expect(QualifiedName(rawValue: "shop.addToCart")?.parts == ["shop", "addToCart"])
        #expect(QualifiedName(rawValue: "shop.addToCart")?.namespace == "shop")
        #expect(QualifiedName(rawValue: "shop.addToCart")?.member == "addToCart")
        #expect(QualifiedName(rawValue: "a.b.c.d") != nil)
        for text in ["", "a.b.c.d.e", "shop.", ".shop", "shop..cart", "Shop.cart"] {
            #expect(QualifiedName(rawValue: text) == nil, "\(text)")
        }
    }

    @Test func aComponentTypeIsASwiftTypeName() {
        #expect(ComponentType(rawValue: "ListRow") != nil)
        #expect(ComponentType(rawValue: "app.VideoView")?.isAppComponent == true)
        for text in ["listRow", "app.videoView", "kit.VideoView", "List Row", ""] {
            #expect(ComponentType(rawValue: text) == nil, "\(text)")
        }
    }

    @Test func aStringKeyIsDottedLowerCamelCase() {
        #expect(StringKey(rawValue: "product.addToCart") != nil)
        #expect(StringKey(rawValue: "common.loadFailed.title") != nil)
        for text in ["", "Product.add", "product..add", "product add", "product.add-to-cart"] {
            #expect(StringKey(rawValue: text) == nil, "\(text)")
        }
    }

    @Test func aStatePathIsAScopeAndAKey() {
        #expect(StatePath("screen.quantity") == StatePath(scope: .screen, key: "quantity"))
        #expect(StatePath("app.cartCount")?.description == "app.cartCount")
        for text in ["params.id", "screen", "screen.", "data.product", "screen.a.b"] {
            #expect(StatePath(text) == nil, "\(text)")
        }
    }

    @Test func aVersionIsMajorAndMinor() {
        #expect(FormatVersion("0.1") == .current)
        #expect(FormatVersion("1.12")?.description == "1.12")
        #expect(FormatVersion("0.2")! > .current)
        for text in ["", "1", "1.2.3", "v1.0"] {
            #expect(FormatVersion(text) == nil, "\(text)")
        }
    }

    @Test func aTypeIsReadFromItsName() {
        #expect(ValueType(parsing: "list<Product>?") == .optional(.list(.named("Product"))))
        #expect(ValueType(parsing: "decimal") == .decimal)
        #expect(ValueType(parsing: "money")?.description == "money")
        // Product words are a kit's own enumerations and records, never built-in types.
        for text in ["", "list<list<id>>", "Product??", "product", "list<>", "map<string>", "price", "deliveryStatus"] {
            #expect(ValueType(parsing: text) == nil, "\(text)")
        }
    }

    @Test func aPointerEscapesItsTokens() {
        let pointer = JSONPointer.root.appending("a/b").appending("c~d").appending(0)
        #expect(pointer.description == "/a~1b/c~0d/0")
        #expect(JSONPointer.root.description == "")
    }

    @Test func aPointerInALogHidesTokensThatArentNames() {
        let pointer = JSONPointer.root.appending("body").appending("Asha's note").appending(3).appending("$comment")
        #expect(pointer.loggable == "/body/*/3/$comment")
    }
}

/// The diagnostics: stable codes, and one line each.
@Suite struct DiagnosticTests {
    /// Every code's number as published. Tools store these, so a number is never changed or reused: a new code is
    /// added here with the next free number of its group.
    static let published: [(Diagnostic.Code, String)] = [
        (.invalidJSON, "N0101"), (.duplicateKey, "N0102"), (.tooDeep, "N0103"), (.fileTooLarge, "N0104"),
        (.forbiddenCharacter, "N0105"), (.unknownKey, "N0106"), (.missingKey, "N0107"), (.wrongKind, "N0108"),
        (.invalidFormat, "N0109"), (.outOfRange, "N0110"), (.notOneOf, "N0111"), (.unsupportedVersion, "N0112"),
        (.unknownVersion, "N0113"), (.kindMismatch, "N0114"), (.idMismatch, "N0115"), (.looksLikeSecret, "N0116"),
        (.invalidFormula, "N0117"), (.formulaTooComplex, "N0118"), (.invalidType, "N0119"), (.missingManifest, "N0201"),
        (.unexpectedFile, "N0202"), (.projectTooLarge, "N0203"), (.unreadableFile, "N0204"), (.lockMissing, "N0205"),
        (.unlockedFile, "N0206"), (.hashMismatch, "N0207"), (.lockedFileMissing, "N0208"), (.rendererTooOld, "N0209"),
        (.unknownScreen, "N0301"), (.unknownFragment, "N0302"), (.unknownSource, "N0303"), (.unknownEndpoint, "N0304"),
        (.unknownBackend, "N0305"), (.unknownLink, "N0306"), (.unknownAlert, "N0307"), (.unknownActionList, "N0308"),
        (.unknownTheme, "N0309"), (.unknownStringKey, "N0310"), (.unknownComponent, "N0311"), (.unknownType, "N0312"),
        (.unknownState, "N0313"), (.unknownProvider, "N0314"), (.unknownSettings, "N0315"), (.unknownTab, "N0316"),
        (.duplicateNodeID, "N0317"), (.duplicateName, "N0318"), (.reservedName, "N0319"), (.typeMismatch, "N0401"),
        (.unknownProperty, "N0402"),
        (.missingProperty, "N0403"), (.textNeedsWords, "N0404"), (.bindingNotWritable, "N0405"),
        (.optionalNotProven, "N0406"), (.unknownName, "N0407"), (.unknownFunction, "N0408"),
        (.wrongArgumentCount, "N0409"), (.unknownSlot, "N0410"), (.unknownEvent, "N0411"),
        (.childrenNotAllowed, "N0412"), (.missingSlot, "N0413"), (.parameterMismatch, "N0414"),
        (.constantRequired, "N0415"), (.bindingRequired, "N0416"), (.valueOutOfRange, "N0417"),
        (.capabilityNotDeclared, "N0501"), (.capabilityNotRegistered, "N0502"), (.capabilityUnused, "N0503"),
        (.userActionRequired, "N0504"), (.sensitiveFlow, "N0505"), (.remoteSettingGatesFeature, "N0506"),
        (.sensitivePersisted, "N0507"), (.invalidSettingsEndpoint, "N0508"), (.unreachableScreen, "N0601"),
        (.runCycle, "N0602"), (.fragmentCycle, "N0603"), (.fragmentTooDeep, "N0604"), (.tooManyNodes, "N0605"),
        (.actionsTooDeep, "N0606"), (.deepLinkParameters, "N0607"), (.missingAccessibleName, "N0608"),
        (.missingHeader, "N0609"), (.missingStringCatalog, "N0701"), (.missingLocalization, "N0702"),
        (.argumentCountMismatch, "N0703"), (.unusedString, "N0704"), (.contentMismatch, "N0801")
    ]

    @Test func everyCodeKeepsItsPublishedNumber() {
        #expect(Set(Diagnostic.Code.allCases) == Set(Self.published.map(\.0)))
        for (code, number) in Self.published {
            #expect(code.number == number, "\(code)")
        }
        let numbers = Diagnostic.Code.allCases.map(\.number)
        #expect(Set(numbers).count == numbers.count)
        #expect(!numbers.contains("N0000"))
    }

    @Test func aDiagnosticEncodesForATool() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let named = Diagnostic(
            .unknownScreen, file: "app.namus.json", at: JSONPointer.root.appending("navigation"),
            "No screen is called hme. Did you mean home?", candidates: ["home"]
        )
        #expect(String(bytes: try encoder.encode(named), encoding: .utf8) == """
            {"candidates":["home"],"code":"N0301","file":"app.namus.json","message":"No screen is called hme. \
            Did you mean home?","name":"unknownScreen","pointer":"/navigation","severity":"error"}
            """)
        let plain = Diagnostic(
            .unreachableScreen, .warning, file: "screens/draft.namus.json", at: .root, "Nothing opens it."
        )
        #expect(String(bytes: try encoder.encode(plain), encoding: .utf8) == """
            {"code":"N0601","file":"screens/draft.namus.json","message":"Nothing opens it.","name":"unreachableScreen",\
            "pointer":"","severity":"warning"}
            """)
    }

    /// A formula with a problem at one place: the character a person counts to it, from 1, and its offset in
    /// Unicode scalars, from 0.
    struct Misplaced: Sendable, CustomTestStringConvertible {
        let source: String
        let character: Int
        let scalarOffset: Int
        var testDescription: String { source.debugDescription }
    }

    /// A token out of place, an unknown function and a call with too many arguments are placed where they start; a
    /// formula that ends too soon, at its end. An accent written as its own scalar is one character and two scalars.
    @Test(arguments: [
        Misplaced(source: "1 + )", character: 5, scalarOffset: 4),
        Misplaced(source: "1 + frob(2)", character: 5, scalarOffset: 4),
        Misplaced(source: "2 * length('a', 'b')", character: 5, scalarOffset: 4),
        Misplaced(source: "1 +", character: 4, scalarOffset: 3),
        Misplaced(source: "'e\u{301}' + )", character: 7, scalarOffset: 7)
    ])
    func aFormulasDiagnosticSaysWhereInTheFormula(_ misplaced: Misplaced) throws {
        let error = #expect(throws: LanguageError.self) { try Formula(parsing: misplaced.source) }
        let diagnostic = try #require(error?.diagnostics.first)
        #expect(diagnostic.message.hasPrefix("At character \(misplaced.character) of the formula: "))
        #expect(diagnostic.formulaOffset == misplaced.scalarOffset)
    }

    @Test func aFormulaWrongAsAWholeHasNoPlace() throws {
        let long = String(repeating: "1 + ", count: Limits.standard.formulaLength) + "1"
        let error = #expect(throws: LanguageError.self) { try Formula(parsing: long) }
        let diagnostic = try #require(error?.diagnostics.first)
        #expect(diagnostic.formulaOffset == nil)
        #expect(!diagnostic.message.hasPrefix("At character"))
    }

    @Test func aFormulasPlaceIsEncodedForATool() throws {
        let error = #expect(throws: LanguageError.self) { try Formula(parsing: "1 + )") }
        let diagnostic = try #require(error?.diagnostics.first)
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(diagnostic)) as? [String: Any]
        #expect(encoded?["offset"] as? Int == 4)
    }

    @Test func aDiagnosticReadsAsOneLine() {
        let diagnostic = Diagnostic(
            .unknownKey,
            file: "screens/home.namus.json",
            at: JSONPointer.root.appending("body"),
            "Remove it."
        )
        #expect(diagnostic.description == "screens/home.namus.json#/body: error N0106 unknownKey: Remove it.")
    }

    @Test func anErrorLogsOnlyCountsAndCodes() {
        let error = LanguageError.invalid([
            Diagnostic(.unknownKey, file: "a", at: .root, "Asha's note"),
            Diagnostic(.unusedString, .warning, file: "b", at: .root, "x")
        ])
        #expect(error.logDescription == "LanguageError.invalid errors=1 first=N0106")
        #expect(
            LanguageError.settingsRejected(.notCanonical).logDescription
                == "LanguageError.settingsRejected notCanonical"
        )
    }

    @Test func theStandardLimitsAreTheDocumentedOnes() {
        let limits = Limits.standard
        #expect(limits.fileBytes == 512 * 1024)
        #expect(limits.nodesPerScreen == 2_000)
        #expect(limits.fragmentDepth == 8)
        #expect(limits.formulaLength == 512)
        #expect(limits.formulaSteps == 10_000)
        #expect(limits.remoteSettingsBytes == 64 * 1024)
        #expect(limits.actionDepth == 4)
    }
}
