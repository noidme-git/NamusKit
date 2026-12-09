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

    @Test("The words name the contact, and differ by reason and by name")
    func words() {
        let ada = SafetyNotice(reason: .looksLikeContact, contactID: Cast.ada.id, contactName: "Ada")
        let bob = SafetyNotice(reason: .looksLikeContact, contactID: Cast.bob.id, contactName: "Bob")
        let keys = SafetyNotice(reason: .keysChanged, contactID: Cast.ada.id, contactName: "Ada")
        #expect(ada.title != bob.title)
        #expect(ada.title != keys.title)
        #expect(ada.message != keys.message)
        #expect(ada.title == Words.looksLikeContactTitle(Words.isolated("Ada")))
        #expect(keys.title == Words.keysChangedTitle(Words.isolated("Ada")))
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
