import Foundation
import Testing
@testable import NamusKitUI

/// The conversation and call molecules' words that hold a count, resolved from the compiled catalog in each language
/// it ships: each takes the language's form for one and for several.
extension PluralWordsMoleculeTests {
    /// A count's words for one and for five, in one language.
    struct Counts: CustomTestStringConvertible, Sendable {
        let language: String
        /// A reaction the person gave too, given once and five times.
        let includingYou: (one: String, five: String)
        /// Reactions past the room.
        let more: (one: String, five: String)
        /// Calls in a row with one person.
        let times: (one: String, five: String)
        /// New messages since the person scrolled away.
        let new: (one: String, five: String)
        var testDescription: String { language }
    }

    @Test(
        "A reaction's count, the reactions past the room, a row's calls and the new messages read in each language",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            Counts(
                language: "en",
                includingYou: ("1, including you", "5, including you"),
                more: ("1 more", "5 more"),
                times: ("1 time", "5 times"),
                new: ("1 new", "5 new")
            ),
            Counts(
                language: "hi",
                includingYou: ("1, आप सहित", "5, आप सहित"),
                more: ("1 और", "5 और"),
                times: ("1 बार", "5 बार"),
                new: ("1 नया", "5 नए")
            ),
            Counts(
                language: "ta",
                includingYou: ("1, நீங்கள் உட்பட", "5, நீங்கள் உட்பட"),
                more: ("மேலும் 1", "மேலும் 5"),
                times: ("1 முறை", "5 முறை"),
                new: ("1 புதியது", "5 புதியவை")
            ),
            Counts(
                language: "te",
                includingYou: ("1, మీతో సహా", "5, మీతో సహా"),
                more: ("మరో 1", "మరో 5"),
                times: ("1 సారి", "5 సార్లు"),
                new: ("1 కొత్తది", "5 కొత్తవి")
            )
        ]
    )
    func conversationCounts(counts: Counts) throws {
        let locale = try #require(BuiltStrings.languages[counts.language])
        func read(_ resource: (Int) -> LocalizedStringResource) -> (String, String) {
            (BuiltStrings.string(resource(1), in: locale), BuiltStrings.string(resource(5), in: locale))
        }
        #expect(read(ReactionStripLook.includingYou) == counts.includingYou)
        #expect(read(ReactionStripLook.more) == counts.more)
        #expect(read(CallRowLook.times) == counts.times)
        #expect(read(SegmentedRingLook.newWords) == counts.new)
    }
}
