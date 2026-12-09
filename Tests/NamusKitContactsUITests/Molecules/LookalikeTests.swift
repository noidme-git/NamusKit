import Foundation
import NamusKitContacts
import NamusKitIdentity
import Testing
@testable import NamusKitContactsUI

@Suite("Names that look alike")
struct LookalikeNameTests {
    @Test("Names look alike, closest first", arguments: [
        ("Ada Lovelace", "Ada Lovelace", LookalikeName.Closeness.same),
        ("Ada Lovelace", "ada lovelace", .sameSkeleton),
        ("Ada Lovelace", "ÁDA LOVELACE", .sameSkeleton),
        ("Ada", "\u{0410}da", .sameSkeleton),                  // a Cyrillic "А"
        ("Bill", "Bi11", .sameSkeleton),                       // ones for "l"s
        ("Bill", "BiII", .sameSkeleton),                       // capital "I"s for "l"s
        ("Noor", "N00r", .sameSkeleton),                       // zeros for "o"s
        ("Arnav", "Amav", .sameSkeleton),                      // "rn" for "m"
        ("Ada", "Ａｄａ", .sameSkeleton),                        // full-width letters
        ("Ada Lovelace", "A.da Love-lace", .sameLetters),
        ("Ada", "A d a", .sameLetters),
        ("Ravi", "RAVI", .sameLetters)                         // the skeleton maps the capital "I" to "l"
    ])
    func alike(_ first: String, _ second: String, _ closeness: LookalikeName.Closeness) {
        #expect(LookalikeName(first).closeness(to: LookalikeName(second)) == closeness)
        #expect(LookalikeName(second).closeness(to: LookalikeName(first)) == closeness)
    }

    @Test("Different names don't look alike", arguments: [
        ("Ada", "Bob"),
        ("Ada", "Adam"),
        ("Ada Lovelace", "Ada Byron"),
        ("Asha", "Usha")
    ])
    func different(_ first: String, _ second: String) {
        #expect(LookalikeName(first).closeness(to: LookalikeName(second)) == nil)
    }

    @Test("A name with no letter or digit looks like nobody's, not even its own", arguments: ["😀", "🇯🇵", "...", " "])
    func noLetters(_ name: String) {
        #expect(LookalikeName(name).letters.isEmpty)
        #expect(LookalikeName(name).closeness(to: LookalikeName(name)) == nil)
        #expect(LookalikeName(name).closeness(to: LookalikeName("Ada")) == nil)
    }

    @Test("Joiners and variation selectors don't change how a name looks")
    func joiners() {
        #expect(LookalikeName.skeleton(of: "A\u{200D}da\u{FE0F}") == LookalikeName.skeleton(of: "Ada"))
    }

    @Test("A skeleton folds case, width, accents and runs of spaces")
    func skeleton() {
        #expect(LookalikeName.skeleton(of: "  Émile   Zola ") == "emile zola")
        #expect(LookalikeName.skeleton(of: "Ｚｏｌａ") == "zola")
    }

    @Test("Scripts other than Latin keep their letters, so their names compare too")
    func otherScripts() {
        #expect(LookalikeName("राम").closeness(to: LookalikeName("राम")) == .same)
        #expect(LookalikeName("राम").closeness(to: LookalikeName("श्याम")) == nil)
        #expect(LookalikeName("さくら").closeness(to: LookalikeName("さくら")) == .same)
    }

    @Test("Closer kinds of likeness order first")
    func order() {
        #expect(LookalikeName.Closeness.same < .sameSkeleton)
        #expect(LookalikeName.Closeness.sameSkeleton < .sameLetters)
    }
}

@Suite("Finding the contact someone new looks like")
struct LookalikeCheckTests {
    let ada = makeContact(Cast.ada, name: "Ada Lovelace")
    let bob = makeContact(Cast.bob, name: "Robert", nickname: "Bob")

    @Test("Someone new with a contact's name looks like that contact")
    func sameName() {
        let check = LookalikeCheck(contacts: [ada, bob])
        #expect(check.contact(resembling: "Ada Lovelace", from: Cast.eve.id) == ada)
        #expect(check.contact(resembling: "ada lovelace", from: Cast.eve.id) == ada)
    }

    @Test("A contact is compared by their nickname and by the name they gave")
    func bothNames() {
        let check = LookalikeCheck(contacts: [ada, bob])
        #expect(check.contact(resembling: "Bob", from: Cast.eve.id) == bob)
        #expect(check.contact(resembling: "Robert", from: Cast.eve.id) == bob)
    }

    @Test("Someone with a contact's own keys is that contact, never a look-alike")
    func ownKeys() {
        let check = LookalikeCheck(contacts: [ada])
        #expect(check.contact(resembling: "Ada Lovelace", from: Cast.ada.id) == nil)
    }

    @Test("No name, or a name like nobody's, looks like no contact")
    func nobody() {
        let check = LookalikeCheck(contacts: [ada, bob])
        #expect(check.contact(resembling: nil, from: Cast.eve.id) == nil)
        #expect(check.contact(resembling: "Cleo", from: Cast.eve.id) == nil)
        #expect(LookalikeCheck(contacts: []).contact(resembling: "Ada", from: Cast.eve.id) == nil)
    }

    @Test("Of several contacts alike, the closest is named")
    func closestWins() {
        let exact = makeContact(Cast.cleo, name: "Ada L")
        let loose = makeContact(Cast.dev, name: "ada l")
        let check = LookalikeCheck(contacts: [loose, exact])
        #expect(check.contact(resembling: "Ada L", from: Cast.eve.id) == exact)
    }

    @Test("Of contacts equally alike, the same one is named whatever their order")
    func stableChoice() {
        let first = makeContact(Cast.cleo, name: "Sam")
        let second = makeContact(Cast.dev, name: "Sam")
        let named = LookalikeCheck(contacts: [first, second]).contact(resembling: "Sam", from: Cast.eve.id)
        #expect(named != nil)
        #expect(LookalikeCheck(contacts: [second, first]).contact(resembling: "Sam", from: Cast.eve.id) == named)
    }

    @Test("The notice names the contact by the name their contact shows")
    func notice() {
        let check = LookalikeCheck(contacts: [bob])
        let notice = check.notice(for: "Robert", from: Cast.eve.id)
        #expect(notice == SafetyNotice(reason: .looksLikeContact, contactID: Cast.bob.id, contactName: "Bob"))
        #expect(check.notice(for: "Cleo", from: Cast.eve.id) == nil)
    }
}
