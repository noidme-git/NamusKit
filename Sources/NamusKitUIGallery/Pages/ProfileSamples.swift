import NamusKitUI
import SwiftUI

/// The samples of the components about people's profiles and the requests between them: a request's action bar and
/// its row, a profile's tile, card, photo gallery and sections, the safety menu, a person's own checks, how well a
/// profile matches what a person asked for, a person's answers to questions, the moment two people match, and the
/// grid of photos a person puts on their own profile, one with room for many that ends at its add slot, and one that
/// takes videos too, with help, that must have one.
enum ProfileSample: String, CaseIterable {
    case requestActionBarNotSent
    case requestActionBarReceived
    case requestActionBarSent
    case requestActionBarAccepted
    case requestRowReceived
    case requestRowSent
    case profileTile
    case profileTileHidden
    case safetyMenu
    case profilePhotoGallery
    case profilePhotoGalleryConcealed
    case profileSection
    case profileCard
    case profileCardShort
    case verificationList
    case matchBreakdown
    case matchBreakdownNoScore
    case answerCard
    case answerCardPoll
    case celebrationOverlay
    case celebrationOverlaySparkle
    case photoSlotGrid
    case photoSlotGridLarge
    case photoSlotGridVideo
}

/// One of the profile samples, drawn with the theme above it.
struct ProfileSampleView: View {
    let sample: ProfileSample

    private static let barWidth: CGFloat = 360
    /// Monday, 30 November 2026: a fixed time, so the samples draw the same each time.
    private static let moment = Date(timeIntervalSince1970: 1_796_000_000)
    /// A person with a photo check and no photo, so the sample needs no loader.
    private static let asha = ProfileSummary(
        id: "sample",
        name: "Asha",
        age: 29,
        verifications: [.photo],
        highlights: [Highlight(Text(verbatim: "Liked you"), systemImage: "heart")]
    )
    /// Asha, online and 3 km away, with no photo either.
    private static let ashaNearby = ProfileSummary(
        id: "sample",
        name: "Asha",
        age: 29,
        verifications: [.photo],
        highlights: [Highlight(Text(verbatim: "Liked you"), systemImage: "heart")],
        distance: Measurement(value: 3, unit: .kilometers),
        presence: .online
    )
    private static let tileWidth: CGFloat = 180
    private static let galleryWidth: CGFloat = 300
    private static let galleryHeight: CGFloat = 420
    /// A visible photo, with no loader in the gallery, and a concealed one.
    private static let photos: [ProfileSummary.Photo] = [
        .visible(id: "first", image: ImageReference(id: "first")),
        .concealed(id: "second", preview: nil)
    ]

    var body: some View {
        // The samples' words are shown as they are, so they never reach the kit's String Catalog.
        switch sample {
        case .requestActionBarNotSent:
            RequestActionBar(
                status: .notSent,
                sendTitle: Text(verbatim: "Send interest"),
                isSaved: .constant(false)
            ) { _ in }
            .frame(width: Self.barWidth)
        case .requestActionBarReceived:
            RequestActionBar(status: .received, isSaved: .constant(true)) { _ in }
                .frame(width: Self.barWidth)
        case .requestActionBarSent:
            RequestActionBar(status: .sent) { _ in }
                .frame(width: Self.barWidth)
        case .requestActionBarAccepted:
            RequestActionBar(status: .accepted) { _ in }
                .frame(width: Self.barWidth)
        case .requestRowReceived:
            RequestRow(
                Self.asha,
                status: .received,
                date: Self.moment,
                detail: Text(verbatim: "Wants to connect"),
                warning: Text(verbatim: "Looks like one of your contacts"),
                isNew: true
            ) {} perform: { _ in }
            .frame(width: Self.barWidth)
        case .requestRowSent:
            RequestRow(
                Self.asha,
                status: .sent,
                date: Self.moment,
                detail: Text(verbatim: "Asked to see your photos")
            ) {} perform: { _ in }
            .frame(width: Self.barWidth)
        case .profileTile:
            ProfileTilePickSample(profile: Self.ashaNearby)
                .frame(width: Self.tileWidth)
        case .profileTileHidden:
            ProfileTile(
                Self.asha,
                isNew: true,
                access: .locked,
                message: Text(verbatim: "Upgrade to see who liked you"),
                requestTitle: Text(verbatim: "See plans"),
                onRequest: {},
                onOpen: {}
            )
            .frame(width: Self.tileWidth)
        case .safetyMenu:
            SafetyMenu(
                name: "Asha",
                reasons: [ReportForm.Reason(id: "fake", title: Text(verbatim: "Fake profile"))],
                reportQuestion: Text(verbatim: "Why are you reporting Asha?"),
                report: { _, _ in },
                block: {},
                more: { Button(String("Hide profile"), systemImage: "eye.slash") {} }
            )
        case .profilePhotoGallery:
            ProfilePhotoGallery(Self.photos, selection: .constant(0))
                .frame(width: Self.galleryWidth, height: Self.galleryHeight)
        case .profilePhotoGalleryConcealed:
            ProfilePhotoGallery(
                Self.photos,
                selection: .constant(1),
                access: .locked,
                message: Text(verbatim: "Asha shares her photos on request"),
                requestTitle: Text(verbatim: "Request photos")
            ) {}
            .frame(width: Self.galleryWidth, height: Self.galleryHeight)
        case .profileSection:
            ProfileSection(
                Text(verbatim: "Family"),
                about: Text(verbatim: "A close family of four, settled in Pune."),
                facts: [
                    Fact(id: "father", label: Text(verbatim: "Father"), value: .shown(Text(verbatim: "Teacher"))),
                    Fact(id: "income", label: Text(verbatim: "Family income"), value: .concealed)
                ]
            ) {}
            .frame(width: Self.barWidth)
        case .profileCard:
            ProfileCard(Self.ravi) {}
                .surface(.card)
                .frame(width: Self.galleryWidth, height: Self.cardHeight)
        case .profileCardShort:
            // Too short for every detail: the photos keep three fifths of it, and under them the name, the presence
            // and the first highlight stay while the headline, the tags and the facts give way.
            ProfileCard(Self.ravi) {}
                .surface(.card)
                .frame(width: Self.galleryWidth, height: Self.galleryHeight)
        case .verificationList:
            VerificationList(Self.checks) { _ in }
                .frame(width: Self.barWidth)
        case .matchBreakdown:
            MatchBreakdown(Text(verbatim: "Your preferences"), score: 0.78, criteria: Self.criteria)
                .frame(width: Self.barWidth)
        case .matchBreakdownNoScore:
            MatchBreakdown(Text(verbatim: "What they're looking for"), criteria: Array(Self.criteria.prefix(2)))
                .frame(width: Self.barWidth)
        case .answerCard:
            AnswerCard(
                Text(verbatim: "The way to win me over"),
                answer: Text(verbatim: "Cook me dinner, then let me choose the film. I'll do the dishes."),
                isLiked: .constant(true)
            ) {}
            .frame(width: Self.barWidth)
        case .answerCardPoll:
            // The answer in the app's own view: a poll, whose results show.
            AnswerCard(Text(verbatim: "Settle this for us"), isLiked: .constant(false)) {
                PollCard(Text(verbatim: "Tea or coffee?"), options: Self.teaOrCoffee, total: 10) { _ in }
            } onComment: {}
            .frame(width: Self.barWidth)
        case .celebrationOverlay, .celebrationOverlaySparkle:
            // Over a stand-in for the other person's photo, the only place its words read; the second sparkles as it
            // shows, where motion isn't reduced.
            MediaBackdrop {
                CelebrationOverlay(
                    Text(verbatim: "It's a match"),
                    message: Text(verbatim: "You and Ravi like each other."),
                    people: [Avatar("Asha", size: .extraLarge), Avatar("Ravi", size: .extraLarge)],
                    sparkles: sample == .celebrationOverlaySparkle,
                    primary: BarAction(String("Send a message")) {},
                    secondary: BarAction(String("Keep browsing")) {}
                )
            }
            .frame(width: Self.barWidth, height: Self.celebrationHeight)
        case .photoSlotGrid:
            PhotoSlotGrid(.constant(Self.ownPhotos), maximum: 6, offersConcealing: true, onAdd: {}, onRetry: { _ in })
                .frame(width: Self.barWidth)
        case .photoSlotGridLarge:
            // Room for 20: the grid ends at the add slot, which says how many more fit, with no empty frames after it.
            PhotoSlotGrid(.constant(Self.ownPhotos), maximum: 20, offersConcealing: true, onAdd: {}, onRetry: { _ in })
                .frame(width: Self.barWidth)
        case .photoSlotGridVideo:
            PhotoSlotGrid(
                .constant(Self.evidence),
                maximum: 5,
                accepts: [.photo, .video],
                help: Text(verbatim: "Show the damage clearly, from more than one side."),
                isRequired: true,
                onAdd: { _ in },
                onRetry: { _ in }
            )
            .frame(width: Self.barWidth)
        }
    }

    /// A person's own photos: the main one, one hidden from others, and one whose upload failed.
    private static let ownPhotos = [
        PhotoSlotGrid.Photo(id: "beach", image: ImageReference(id: "sample-beach")),
        PhotoSlotGrid.Photo(id: "hills", image: ImageReference(id: "sample-hills"), isConcealed: true),
        PhotoSlotGrid.Photo(id: "river", image: ImageReference(id: "sample-river"), upload: .failed)
    ]

    /// A photo and a video of a listing's damage, as a report shows them.
    private static let evidence = [
        PhotoSlotGrid.Photo(id: "front", image: ImageReference(id: "sample-beach")),
        PhotoSlotGrid.Photo(id: "walk", image: ImageReference(id: "sample-river"), kind: .video(length: .seconds(62)))
    ]

    /// A phone's screen less its bars, which the celebration fills.
    private static let celebrationHeight: CGFloat = 560

    /// A poll a person put on their profile, its results shown.
    private static let teaOrCoffee: [PollOption] = [
        PollOption(id: "tea", title: Text(verbatim: "Tea"), voteCount: 6),
        PollOption(id: "coffee", title: Text(verbatim: "Coffee"), voteCount: 4)
    ]

    /// What a person asked for, against a profile: one criterion that matches, one that doesn't, one not known.
    static let criteria: [MatchBreakdown.Criterion] = [
        .init(id: "age", title: Text(verbatim: "Age"), detail: Text(verbatim: "28 to 32"), match: .matches),
        .init(id: "diet", title: Text(verbatim: "Diet"), detail: Text(verbatim: "Vegetarian"), match: .differs),
        .init(id: "smoking", title: Text(verbatim: "Smoking"), match: .unknown)
    ]

    /// A person's own checks, one in each status.
    private static let checks: [VerificationList.Item] = [
        .init(Text(verbatim: "Photo"), kind: .photo, status: .verified),
        .init(
            Text(verbatim: "Government ID"),
            kind: .identity,
            status: .pending,
            detail: Text(verbatim: "Usually a day")
        ),
        .init(Text(verbatim: "Phone number"), kind: .phone, status: .notStarted),
        .init(Text(verbatim: "Email"), kind: .email, status: .failed, detail: Text(verbatim: "The link expired"))
    ]

    /// A person with every detail a card shows, a visible photo and a concealed one.
    private static let ravi = ProfileSummary(
        id: "sample-card",
        name: "Ravi",
        age: 31,
        headline: Text(verbatim: "Teaches music, cooks for friends"),
        photos: Self.photos,
        verifications: [.photo],
        tags: ["Music", "Cooking", "Cricket"].map { Text(verbatim: $0) },
        facts: [
            Fact(id: "height", label: Text(verbatim: "Height"), value: .shown(Text(verbatim: "5′ 10″"))),
            Fact(id: "work", label: Text(verbatim: "Work"), value: .shown(Text(verbatim: "Teacher")))
        ],
        highlights: [Highlight(Text(verbatim: "New here"), systemImage: "sparkles")],
        distance: Measurement(value: 4, unit: .kilometers),
        presence: .online
    )
    private static let cardHeight: CGFloat = 620
}

/// One of the day's picks, new, here for five hours from when the sample first appears, so it counts down rather than
/// starting again at each update.
private struct ProfileTilePickSample: View {
    let profile: ProfileSummary

    @State private var start = Date.now

    var body: some View {
        ProfileTile(profile, isNew: true, expiresAt: start.addingTimeInterval(5 * 60 * 60)) {}
    }
}
