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
    @Test func everyCodeHasItsOwnStableNumber() {
        let numbers = Diagnostic.Code.allCases.map(\.number)
        #expect(Set(numbers).count == numbers.count)
        #expect(!numbers.contains("N0000"))
        #expect(Diagnostic.Code.unknownKey.number == "N0106")
        #expect(Diagnostic.Code.textNeedsWords.number == "N0404")
        #expect(Diagnostic.Code.contentMismatch.number == "N0801")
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
