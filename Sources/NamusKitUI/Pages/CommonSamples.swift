import SwiftUI

/// The samples of the molecules every kind of app shows: the footnote, the feature row, gated content, the sponsored
/// mark, the banner's bar style and links that ask before they open.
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
}

/// One of the common molecules' samples, drawn with the theme above it.
struct CommonSampleView: View {
    let sample: CommonSample

    private static let width: CGFloat = 340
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
                Text(verbatim: "+91 98765 43210").textRole(.body)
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
        }
    }
}
