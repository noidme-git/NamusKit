import Foundation
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension AccessibilityCoverageTests {
    /// What VoiceOver gets from one of the pages' samples: the frame of the template the page fills, a container of
    /// the page's parts, each read as its own component reads it; or, for a page that is one organism full screen,
    /// such as the media viewer, that organism's reading.
    static func pageReading(of sample: PageSample) -> Reading {
        switch sample {
        case .productGrid, .productDetail, .cart, .checkout, .outcome, .profileDetail, .discovery,
             .requests, .profileEdit, .notifications, .conversation, .inbox, .call, .calls, .info,
             .settings, .signIn, .onboarding, .search, .lock, .shareCode,
             .orderDetail, .reviews, .matchList, .deleteAccount,
             .sellerChat, .matchChat, .mediaSend, .placePicker,
             .history, .returns, .productSearch, .landing, .home, .wishlist,
             .updates, .deals, .store:
            .element(TemplateFrameLook.frame)
        case .chatMedia:
            .element(MediaViewerLook.accessibility)
        }
    }

    @Test("A match's own row reads as one group under its heading, and its Comment is the kit's text button")
    func matchIntro() {
        let intro = MatchIntro(entry: MatchChat(.newMatch, now: .now).intro, perform: { _ in }, comment: {})
        let applied = AppliedAccessibilityReading.values(in: intro.frame(width: PhoneScreen.width))
        #expect(applied.last == MatchIntroLook.accessibility, "the row's group, around all it holds")
        #expect(applied.contains(MatchIntroLook.headline), "that the two matched, as its heading")
        #expect(PageChecks.stored(TextButtonStyle.self, in: intro.body).count == 1, "Comment, in the kit's style")
    }
}
