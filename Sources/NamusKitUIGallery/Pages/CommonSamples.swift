import NamusKitUI
import SwiftUI

/// The samples of the components every kind of app shows: the footnote, the feature row, gated content, the sponsored
/// mark, the banner's bar style, links that ask before they open, an entry in a list of what happened, the screen
/// before a system permission, a tip on the theme's card, and an answer the app's model wrote.
enum CommonSample: String, CaseIterable {
    case footnote
    case footnoteLearnMore
    case featureRow
    case featureRowPlain
    case gatedContentLocked
    case gatedContentRequested
    case gatedContentUnlocked
    case sponsoredMark
    case sponsoredMarkPlain
    case bannerBar
    case linkConfirmation
    case notificationRow
    case notificationRowRead
    case permissionPrompt
    case permissionPromptDenied
    case tipCard
    case tipCardPlain
    case generatedAnswerCard
    case generatedAnswerCardGenerating
}

/// One of the common samples, drawn with the theme above it.
struct CommonSampleView: View {
    let sample: CommonSample

    private static let width: CGFloat = 340
    /// When the sample entries happened: a fixed day, so the gallery draws the same words each time.
    private static let notified = Date(timeIntervalSince1970: 1_796_000_000)
    /// A link in words, as a message might hold one.
    static let linkedWords = (try? AttributedString(markdown: "Read [the guide](https://example.com/guide) first."))
        ?? AttributedString("Read the guide first.")

    var body: some View {
        // The samples' words are shown as they are, so they never reach the kit's String Catalog.
        switch sample {
        case .footnote:
            Footnote(Text(verbatim: "Changes apply to new messages only."))
                .frame(width: Self.width)
        case .footnoteLearnMore:
            Footnote(
                Text(verbatim: "Only people you've chatted with can call you."),
                learnMore: Text(verbatim: "Calls from anyone else are silenced and listed under Calls.")
            )
            .frame(width: Self.width)
        case .featureRow:
            FeatureRow(
                Text(verbatim: "Private by design"),
                detail: Text(verbatim: "Messages are sealed on your phone before they leave it."),
                systemImage: "lock.fill"
            )
            .frame(width: Self.width)
        case .featureRowPlain:
            FeatureRow(Text(verbatim: "Works offline"), systemImage: "wifi.slash", tone: .success)
                .frame(width: Self.width)
        case .gatedContentLocked:
            GatedContent(
                state: .locked,
                reason: .acceptance,
                message: Text(verbatim: "Contact details show once she accepts"),
                actionTitle: Text(verbatim: "Send request")
            ) {} content: {
                Text(verbatim: SamplePhoneNumber.full).textRole(.body)
            }
            .frame(width: Self.width)
        case .gatedContentRequested:
            GatedContent(
                state: .requested,
                reason: .request,
                message: Text(verbatim: "Photos show once Asha accepts"),
                actionTitle: Text(verbatim: "Request photos")
            ) {} content: {
                ImagePlaceholder(.empty).frame(height: 80)
            }
            .frame(width: Self.width)
        case .gatedContentUnlocked:
            GatedContent(state: .unlocked, reason: .plan, message: Text(verbatim: "Upgrade to see who liked you")) {
                Text(verbatim: "12 people liked you").textRole(.body)
            }
            .frame(width: Self.width)
        case .sponsoredMark:
            SponsoredMark {}
        case .sponsoredMarkPlain:
            SponsoredMark()
        case .bannerBar:
            Banner(
                Text(verbatim: "Not in your contacts"),
                systemImage: "person.crop.circle.badge.questionmark",
                tone: .warning
            ) {
                Button(String("Block")) {}
            }
            .bannerStyle(BannerStyle.bar)
            .frame(width: Self.width)
        case .linkConfirmation:
            Text(Self.linkedWords)
                .textRole(.body)
                .confirmsOpeningLinks(LinkConfirmation.always)
        case .notificationRow:
            NotificationRow(
                Text(verbatim: "Meera replied to your comment"),
                id: "1",
                date: Self.notified,
                isUnread: true,
                thumbnail: ImageReference(id: "photo")
            ) {
                Avatar("Meera")
            } onOpen: {
            } onDelete: {
            }
            .frame(width: Self.width)
        case .notificationRowRead:
            NotificationRow(
                Text(verbatim: "Your booking for Saturday is confirmed"),
                id: "2",
                date: Self.notified,
                isUnread: false
            ) {
                IconTile(Icon(systemImage: "calendar"), fill: .accent)
            } onOpen: {
            } onDelete: {
            }
            .frame(width: Self.width)
        case .permissionPrompt:
            permissionPrompt(.notDetermined)
        case .permissionPromptDenied:
            permissionPrompt(.denied)
        case .tipCard:
            // The card the style draws for each tip: the gallery has no TipKit datastore to show a tip from.
            TipCardStyle.Card(
                tipID: "starring",
                image: Image(systemName: "star"),
                title: Text(verbatim: "Star a message"),
                message: Text(verbatim: "Starred messages stay at the top of the chat, so they're easy to find."),
                actions: [TipCardStyle.Action(id: "learn-more", title: Text(verbatim: "Learn more")) {}],
                close: {}
            )
            .frame(width: Self.width)
        case .tipCardPlain:
            TipCardStyle.Card(
                tipID: "swipe-to-reply",
                image: nil,
                title: Text(verbatim: "Swipe a message to reply to it"),
                message: nil,
                actions: [],
                close: {}
            )
            .frame(width: Self.width)
        case .generatedAnswerCard:
            // Done, rated Helpful, with what it cites under it.
            GeneratedAnswerCard(
                disclosure: Self.generatedDisclosure,
                phase: .done(Text(verbatim: "Yes: turn on backups in Settings to bring your chats to a new phone.")),
                feedback: Self.answerRatings,
                chosenFeedback: "up",
                citations: { Text(verbatim: "From the help centre").textRole(.footnote) }
            )
            .frame(width: Self.width)
        case .generatedAnswerCardGenerating:
            GeneratedAnswerCard(disclosure: Self.generatedDisclosure, phase: .generating)
                .frame(width: Self.width)
        }
    }

    /// The app's disclosure over a generated answer.
    private static var generatedDisclosure: Highlight {
        Highlight(Text(verbatim: "AI-generated"), systemImage: "sparkles")
    }

    /// The app's two ratings of a generated answer.
    private static var answerRatings: [MenuAction] {
        [
            MenuAction(id: "up", String("Helpful"), systemImage: "hand.thumbsup") {},
            MenuAction(id: "down", String("Not helpful"), systemImage: "hand.thumbsdown") {}
        ]
    }

    /// The screen before the camera's permission, with `status`.
    private func permissionPrompt(_ status: PermissionStatus) -> some View {
        PermissionPrompt(Text(verbatim: "Take photos and videos"), systemImage: "camera.fill", status: status) {
            FeatureRow(
                Text(verbatim: "Share a moment"),
                detail: Text(verbatim: "Send photos the moment you take them."),
                systemImage: "photo"
            )
        } request: {
        } openSettings: {
        }
        .frame(width: Self.width, height: 520)
    }
}
