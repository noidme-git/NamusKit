import SwiftUI
@testable import NamusKitUI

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
             .sellerChat, .matchChat, .mediaSend, .placePicker:
            .element(TemplateFrameLook.frame)
        case .chatMedia:
            .element(MediaViewerLook.accessibility)
        }
    }
}
