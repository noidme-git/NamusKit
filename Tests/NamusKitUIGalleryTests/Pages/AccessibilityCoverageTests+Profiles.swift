import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension AccessibilityCoverageTests {
    /// What VoiceOver gets from one of the profile samples.
    static func profileReading(of sample: ProfileSample) -> Reading { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .requestActionBarNotSent, .requestActionBarReceived, .requestActionBarSent, .requestActionBarAccepted:
            // Where the request stands and the save toggle first, each its own element; then the buttons.
            .element(RequestActionBarLook.summaryAccessibility)
        case .requestRowReceived:
            // "Unread" read first; Accept and Decline follow as buttons of their own.
            .element(RequestRowLook.newAccessibility)
        case .requestRowSent:
            // One button, with Withdraw and Remind among its actions.
            .element(RequestRowLook.openAccessibility(named: [.cancel, .remind]))
        case .profileTile:
            // One button: "New" first, then the name and age, the check, the presence, the distance, the highlight and
            // the time left.
            .element(ProfileTileLook.newBadgeAccessibility)
        case .profileTileHidden:
            // A group: "New" first, then the app's reason in the person's place and its way forward; never the name.
            .element(ProfileTileLook.hiddenAccessibility)
        case .safetyMenu:
            // A button named More Actions, whose items are the app's and Report… and Block.
            .element(OverflowMenuLook.accessibility())
        case .profilePhotoGallery, .profilePhotoGalleryConcealed:
            // A group named Photos holding the current photo, then the bars; the halves are left to the bars, and a
            // concealed photo reads the app's message in its place, then the request button.
            .element(CarouselLook.accessibility(title: Text(KitWords.photos)))
        case .profileSection:
            // The title as a heading, the words, each fact as one element, the hidden one as Hidden, then the button.
            .element(FactRowLook.accessibility)
        case .profileCard, .profileCardShort:
            // One element, the details' words in order, with View Profile as its action; the photos skipped.
            .element(ProfileCardLook.accessibility(canExpand: true))
        case .verificationList:
            // Each row one element: the check's name, the app's line, where it stands, then its action, as a button.
            .element(VerificationListLook.statusAccessibility(.verified))
        case .matchBreakdown, .matchBreakdownNoScore:
            // The header as a button, with the score as a percentage where there's one; each criterion one element.
            .element(MatchBreakdownLook.criterionAccessibility(ProfileSampleView.criteria[0]))
        case .answerCard, .answerCardPoll:
            // A group: the question as a heading, the answer, then Comment and the heart as a toggle, each its own.
            .element(AnswerCardLook.cardAccessibility)
        case .celebrationOverlay, .celebrationOverlaySparkle:
            // A group VoiceOver stays inside: the faces by name, the title as a heading, the line, then the actions;
            // the sparkle never read.
            .element(CelebrationOverlayLook.accessibility(canEscape: true))
        case .photoSlotGrid:
            // Each photo a button read by its place, main and hidden, with its menu's actions by name; each upload's
            // control its own button; then "Add Photo", with how many more fit; the empty slots skipped.
            .element(PhotoSlotGridLook.addAccessibility([.photo], isRequired: false, placesLeft: 3))
        case .photoSlotGridLarge:
            // The same photos, then "Add Photo" with the 17 places left of 20; no empty frames after it to skip.
            .element(PhotoSlotGridLook.addAccessibility([.photo], isRequired: false, placesLeft: 17))
        case .photoSlotGridVideo:
            // A video read with its length in words; then "Add Photo, required" and "Add Video, required"; the help
            // read after the grid as it's drawn.
            .element(PhotoSlotGridLook.addAccessibility([.video], isRequired: true, placesLeft: 3))
        }
    }
}
