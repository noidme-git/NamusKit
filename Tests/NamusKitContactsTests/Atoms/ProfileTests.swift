import Foundation
import NamusKitContacts
import Testing

/// A name as given, and as a profile keeps it.
struct NameCase: Sendable, CustomTestStringConvertible {
    let given: String
    let kept: String?
    let reason: String

    var testDescription: String { reason }
}

struct ProfileTests {
    static let cleanedNames: [NameCase] = [
        NameCase(given: "Ada Lovelace", kept: "Ada Lovelace", reason: "a plain name stays as it is"),
        NameCase(given: "  Ada  ", kept: "Ada", reason: "spaces at either end go"),
        NameCase(given: "Ada \n\t  Lovelace", kept: "Ada Lovelace", reason: "a run of whitespace becomes one space"),
        NameCase(given: "Ada\u{2028}Lovelace", kept: "Ada Lovelace", reason: "a line separator becomes a space"),
        NameCase(given: "Ada\u{00A0}Lovelace", kept: "Ada Lovelace", reason: "a no-break space becomes a space"),
        NameCase(given: "\u{202E}Ada", kept: "Ada", reason: "a right-to-left override goes"),
        NameCase(given: "Ada\u{2066}\u{2069}", kept: "Ada", reason: "directional isolates go"),
        NameCase(given: "\u{200E}Ada\u{200F}", kept: "Ada", reason: "direction marks go"),
        NameCase(given: "A\u{200B}da", kept: "Ada", reason: "a zero-width space goes"),
        NameCase(given: "\u{FEFF}Ada", kept: "Ada", reason: "a byte order mark goes"),
        NameCase(given: "Ada\u{0007}", kept: "Ada", reason: "a control character goes"),
        NameCase(given: "\u{3164}", kept: nil, reason: "a Hangul filler alone is no name"),
        NameCase(given: "\u{2800}\u{115F}", kept: nil, reason: "a braille blank and a Hangul filler are no name"),
        NameCase(given: "   ", kept: nil, reason: "whitespace alone is no name"),
        NameCase(given: "", kept: nil, reason: "an empty name is no name"),
        NameCase(given: "क्\u{200D}ष", kept: "क्\u{200D}ष", reason: "a zero-width joiner in Devanagari stays"),
        NameCase(given: "स्\u{200C}त", kept: "स्\u{200C}त", reason: "a zero-width non-joiner stays"),
        NameCase(given: "👩\u{200D}💻", kept: "👩\u{200D}💻", reason: "an emoji sequence keeps its joiner"),
        NameCase(given: "\u{200D}", kept: nil, reason: "a zero-width joiner alone is no name"),
        NameCase(given: "\u{200C}\u{200D} \u{200C}", kept: nil, reason: "joiners with nothing to join are no name"),
        NameCase(given: "\u{FE0F}\u{FE0F}", kept: nil, reason: "variation selectors alone are no name"),
        NameCase(given: "\u{0301}\u{0308}", kept: nil, reason: "combining marks alone are no name"),
        NameCase(given: "\u{E0100}", kept: nil, reason: "an ideographic variation selector alone is no name"),
        NameCase(given: "\u{200D}Ada", kept: "Ada", reason: "a joiner before the first letter goes"),
        NameCase(given: "\u{FE0F}Ada", kept: "Ada", reason: "a variation selector before the first letter goes"),
        NameCase(
            given: "Ada \u{0301}\u{200D}Lovelace",
            kept: "Ada Lovelace",
            reason: "marks and joiners at the start of a word, with no letter to sit on, go"
        ),
        NameCase(given: "❤\u{FE0F}", kept: "❤\u{FE0F}", reason: "an emoji keeps the variation selector after it"),
        NameCase(given: "1\u{FE0F}\u{20E3}", kept: "1\u{FE0F}\u{20E3}", reason: "a keycap keeps its selector and mark"),
        NameCase(given: "e\u{0301}", kept: "\u{00E9}", reason: "a name is put in composed form"),
        NameCase(
            given: "e\u{200B}\u{0301}",
            kept: "\u{00E9}",
            reason: "a name is composed once hidden characters are gone, so none can keep a letter and its mark apart"
        ),
        NameCase(
            given: "\u{1F3F4}\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}",
            kept: "\u{1F3F4}\u{E0067}\u{E0062}\u{E0065}\u{E006E}\u{E0067}\u{E007F}",
            reason: "a flag's emoji tag sequence keeps its tags"
        ),
        NameCase(
            given: "Ada\u{E0067}\u{E0062}",
            kept: "Ada",
            reason: "tag characters outside an emoji tag sequence go"
        ),
        NameCase(
            given: "\u{1F3F4}\u{E0067}\u{E007F}\u{E0067}",
            kept: "\u{1F3F4}\u{E0067}\u{E007F}",
            reason: "a tag after the cancel tag goes"
        ),
        // No precomposed "x" carries any of these marks, so composing the name doesn't change how many there are.
        NameCase(
            given: "x\u{0300}\u{0301}\u{0302}\u{0303}\u{0304}\u{0306}",
            kept: "x\u{0300}\u{0301}\u{0302}\u{0303}",
            reason: "a letter keeps at most four combining marks"
        )
    ]

    @Test("Names are cleaned when a profile is made", arguments: cleanedNames)
    func namesAreCleaned(_ name: NameCase) {
        // Strings compare by canonical equivalence, so compare the scalars, which show the form a name is kept in.
        let scalars = { (name: String?) in name.map { Array($0.unicodeScalars) } }
        #expect(scalars(Profile(name: name.given).name) == scalars(name.kept))
    }

    @Test("A name set later is cleaned too")
    func namesSetLaterAreCleaned() {
        var profile = Profile(name: "Ada")
        profile.name = "  Grace\u{202E} Hopper "
        #expect(profile.name == "Grace Hopper")
    }

    @Test("A long name is cut to the maximum number of characters")
    func longNamesAreCut() throws {
        let name = try #require(Profile(name: String(repeating: "x", count: 100)).name)
        #expect(name.count == Profile.maximumNameLength)
    }

    @Test("A long name of large characters is cut to 256 bytes, never inside a character")
    func longNamesAreCutByBytes() throws {
        let family = "👨\u{200D}👩\u{200D}👧\u{200D}👦"
        let name = try #require(Profile(name: String(repeating: family, count: 30)).name)
        #expect(name.utf8.count <= 256)
        #expect(name.allSatisfy { $0 == Character(family) })
        #expect(name.isEmpty == false)
    }

    @Test("Cutting a name never leaves a space at its end")
    func cuttingLeavesNoTrailingSpace() throws {
        let name = try #require(Profile(name: String(repeating: "x", count: 63) + " y").name)
        #expect(name == String(repeating: "x", count: 63))
    }

    @Test("Empty app data is no app data")
    func emptyAppDataIsNil() throws {
        #expect(try Profile(name: nil, appData: Data()).appData == nil)
        var profile = try Profile(name: nil, appData: Data([1]))
        try profile.setAppData(Data())
        #expect(profile.appData == nil)
    }

    @Test("App data is kept as given")
    func appDataIsKept() throws {
        let data = Data([0, 1, 2, 255])
        #expect(try Profile(name: "Ada", appData: data).appData == data)
    }

    @Test("A profile refuses app data over the maximum, however it's set, and takes the maximum")
    func appDataLimit() throws {
        let longest = Data(repeating: 7, count: Profile.maximumAppDataLength)
        let tooLong = Data(count: Profile.maximumAppDataLength + 1)
        #expect(throws: ContactsError.appDataTooLong) {
            try Profile(name: "Ada", appData: tooLong)
        }
        var profile = try Profile(name: "Ada", appData: longest)
        #expect(profile.appData == longest)
        #expect(throws: ContactsError.appDataTooLong) {
            try profile.setAppData(tooLong)
        }
        #expect(profile.appData == longest, "a refused change keeps what was there")
    }
}
