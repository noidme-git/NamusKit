import Foundation
import Testing
@testable import NamusKitUI

/// The words more than one component says, owned once, and the words the kit can speak itself.
struct KitWordsTests {
    @Test("Each shared word is one entry, in English as the components show it")
    func sharedWords() {
        let english = Locale(identifier: "en_IN")
        #expect(BuiltStrings.string(KitWords.send, in: english) == "Send")
        #expect(BuiltStrings.string(KitWords.tryAgain, in: english) == "Try Again")
        #expect(KitWords.send.key == "Send")
        #expect(KitWords.tryAgain.key == "Try Again")
        #expect(KitWords.newCount(3).key == "%lld new")
    }

    @Test("Spoken words are the string as it is, or the resource in the view's locale")
    func spokenWords() {
        #expect(SpokenWords.plain("Offline").resolved(in: Locale(identifier: "hi")) == "Offline")
        let resource = LocalizedStringResource("Close", bundle: #bundle)
        #expect(SpokenWords.resource(resource).resolved(in: Locale(identifier: "en")) == "Close")
    }
}
