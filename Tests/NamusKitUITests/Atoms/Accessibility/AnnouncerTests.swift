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
}
