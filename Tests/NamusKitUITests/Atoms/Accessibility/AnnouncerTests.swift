import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct AnnouncerTests {
    /// The system's announcer posts to VoiceOver, which a test can't hear; what's checked is that the views below
    /// read the one the environment gives, so a test hears every announcement.
    @Test("The views below announce through the environment's announcer, a test's where it puts one")
    func environmentCarriesIt() {
        let heard = HeardAnnouncements()
        var environment = EnvironmentValues()
        environment.announcer = Announcer { heard.announce($0) }
        environment.announcer.announce("Copied")
        #expect(heard.words == ["Copied"])
    }

    /// Each view resolved the kit's words for an announcement by hand, one copy of the rule in each.
    @Test(
        "The kit's words are announced as they read in the view's locale, not the device's",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations")
    )
    func kitWordsInLocale() throws {
        let heard = HeardAnnouncements()
        let announcer = Announcer { heard.announce($0) }
        let hindi = try #require(BuiltStrings.languages["hi"])
        let english = try #require(BuiltStrings.languages["en"])
        announcer.announce(InProgressAnnouncement.words, in: hindi)
        announcer.announce(InProgressAnnouncement.words, in: english)
        #expect(heard.words == [BuiltStrings.string(InProgressAnnouncement.words, in: hindi), "In progress"])
        #expect(heard.words.first != "In progress", "the Hindi words")
    }
}
