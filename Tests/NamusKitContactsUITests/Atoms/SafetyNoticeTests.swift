import Foundation
import NamusKitTesting
import NamusKitUI
import SwiftUI
import Testing
@testable import NamusKitContactsUI

@Suite("Safety notices")
struct SafetyNoticeTests {
    @Test("Both reasons warn, each with a symbol of its own", arguments: SafetyNotice.Reason.allCases)
    func toneAndSymbol(_ reason: SafetyNotice.Reason) {
        let notice = SafetyNotice(reason: reason, contactID: Cast.ada.id, contactName: "Ada")
        #expect(notice.tone == .warning)
        #expect(notice.systemImage.isEmpty == false)
    }

    @Test("The two reasons show different symbols")
    func distinctSymbols() {
        let looksLike = SafetyNotice(reason: .looksLikeContact, contactID: Cast.ada.id, contactName: "Ada")
        let keys = SafetyNotice(reason: .keysChanged, contactID: Cast.ada.id, contactName: "Ada")
        #expect(looksLike.systemImage != keys.systemImage)
    }

    // SwiftUI's Text can't be compared reliably: two made alike can differ. So the words are checked in the kit's
    // String Catalog, where every one of them must have its translations.
    @Test("Every word the kit shows is in its String Catalog, translated", arguments: [
        "Safety number verified",
        "Not the %@ in your contacts",
        "It has the name of your contact %@ but not their keys. Check with them another way first.",
        "%@'s keys changed",
        "Compare safety numbers again to check it's still them."
    ])
    func catalog(_ key: String) throws {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent() // Atoms
            .deletingLastPathComponent() // NamusKitContactsUITests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent()
            .appending(path: "Sources/NamusKitContactsUI/Resources/Localizable.xcstrings")
        let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        let strings = try #require(catalog?["strings"] as? [String: Any])
        let entry = try #require(strings[key] as? [String: Any], "\(key) isn't in the catalog")
        let localizations = try #require(entry["localizations"] as? [String: Any])
        #expect(Set(localizations.keys).isSuperset(of: ["en", "hi", "ta", "te"]))
    }

    @Test("A name sits between Unicode isolates, whatever its script", arguments: SampleText.edgeCases)
    func isolatedNames(_ name: String) {
        let isolated = Words.isolated(name)
        #expect(isolated.first == Words.isolateStart)
        #expect(isolated.last == Words.isolateEnd)
        #expect(isolated.unicodeScalars.dropFirst().dropLast().elementsEqual(name.unicodeScalars))
    }

    @Test("Notices with the same reason, contact and name are equal")
    func equality() {
        let first = SafetyNotice(reason: .keysChanged, contactID: Cast.ada.id, contactName: "Ada")
        #expect(first == SafetyNotice(reason: .keysChanged, contactID: Cast.ada.id, contactName: "Ada"))
        #expect(first != SafetyNotice(reason: .keysChanged, contactID: Cast.bob.id, contactName: "Ada"))
    }
}
