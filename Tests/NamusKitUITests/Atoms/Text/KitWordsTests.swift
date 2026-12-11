import Foundation
import Testing
@testable import NamusKitUI

/// The words more than one view says, each owned once.
struct KitWordsTests {
    @Test(
        "Each shared word is one catalogue entry, in English as the views show it",
        arguments: [
            (KitWords.cancel, "Cancel"),
            (KitWords.copy, "Copy"), (KitWords.delete, "Delete"), (KitWords.dismiss, "Dismiss"),
            (KitWords.send, "Send"), (KitWords.tryAgain, "Try Again"), (KitWords.unavailable, "Unavailable")
        ]
    )
    func sharedWord(_ word: LocalizedStringResource, english: String) {
        #expect(word.key == english)
        #expect(BuiltStrings.string(word, in: Locale(identifier: "en_IN")) == english)
    }

    @Test("How many are new is one plural entry, read in the form its number takes")
    func newCount() {
        #expect(KitWords.newCount(3).key == "%lld new")
        #expect(BuiltStrings.string(KitWords.newCount(3), in: Locale(identifier: "en_IN")) == "3 new")
    }
}
