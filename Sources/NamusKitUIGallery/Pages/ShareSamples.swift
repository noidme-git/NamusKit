import NamusKitUI
import SwiftUI

/// The samples of the components for what people share or check with each other: a place, a contact
/// someone shared, a document, a poll, alone and in the person's own bubble, a location shared once or live, a courier
/// on the way, and a security code two people compare.
enum ShareSample: String, CaseIterable {
    case placeRow
    case placeRowCurrentLocation
    case sharedContactCard
    case sharedContactCardKnown
    case sharedContactCardYou
    case securityCodeCard
    case securityCodeCardVerified
    case securityCodeCardChanged
    case fileCard
    case fileCardOnDevice
    case pollCard
    case pollCardResults
    case pollCardInBubble
    case locationCard
    case locationCardLive
    case locationCardCourier
}

/// One of the sharing samples, drawn with the theme above it.
struct ShareSampleView: View {
    let sample: ShareSample

    private static let width: CGFloat = 340
    // The samples' words are shown as they are, so they never reach the kit's String Catalog.
    static let placeName = Text(verbatim: "Corner Café")
    static let hereName = Text(verbatim: "Current location")
    private static let code = "37281 04815 99210 66473 12058 74391"
    private static let payload = "sample-pairing-payload"
    static let fileName = "Lease agreement.pdf"
    static let fileDetail = Text(verbatim: "PDF · 12 pages · 2.4 MB")
    private static let nothing = {}
    static let pollQuestion = Text(verbatim: "Where shall we meet?")
    private static let vote: (PollOption.ID) -> Void = { _ in }
    static let placeAddress = Text(verbatim: "12 Market Road")
    private static let place = PlaceSummary(
        id: "corner-cafe",
        name: placeName,
        address: placeAddress,
        systemImage: "cup.and.saucer.fill",
        snapshot: ImageReference(id: "corner-cafe-map")
    )

    /// Who voted for the station, under its row.
    private static let voters = [Avatar("Asha Rao", size: .small), Avatar("Ravi Kumar", size: .small)]
    /// Monday, 30 November 2026, 00:53 UTC: when the poll in a bubble was sent, fixed so its time draws the same.
    private static let sent = Date(timeIntervalSince1970: 1_796_000_000)

    /// Two options, with their votes and the person's choice where the results show.
    static func pollOptions(hasResults: Bool) -> [PollOption] {
        [
            PollOption(id: "station", title: Text(verbatim: "The station"), voteCount: hasResults ? 3 : nil,
                       isChosen: hasResults),
            PollOption(id: "cafe", title: Text(verbatim: "The café"), voteCount: hasResults ? 1 : nil)
        ]
    }

    var body: some View {
        switch sample {
        case .placeRow:
            PlaceRow(
                Self.placeName,
                address: Text(verbatim: "12 Market Road"),
                distance: Measurement(value: 2.4, unit: .kilometers),
                systemImage: "cup.and.saucer.fill",
                index: 0,
                isChosen: true
            ) {}
            .frame(width: Self.width)
        case .placeRowCurrentLocation:
            PlaceRow(Self.hereName, index: 1, isCurrentLocation: true) {}
                .frame(width: Self.width)
        case .sharedContactCard:
            SharedContactCard("Asha Rao", subtitle: Text(verbatim: SamplePhoneNumber.full), relation: .unknown) {
            } onAction: { _ in
            }
            .frame(width: Self.width)
        case .sharedContactCardKnown:
            SharedContactCard("Ravi Kumar", relation: .known) {} onAction: { _ in }
                .frame(width: Self.width)
        case .sharedContactCardYou:
            SharedContactCard("Ada Lovelace", relation: .you) {} onAction: { _ in }
                .frame(width: Self.width)
        case .securityCodeCard:
            SecurityCodeCard(code: Self.code, payload: Self.payload) {} onMarkVerified: {}
                .frame(width: Self.width)
        case .securityCodeCardVerified:
            SecurityCodeCard(code: Self.code, payload: Self.payload, status: .verified) {}
                .frame(width: Self.width)
        case .securityCodeCardChanged:
            SecurityCodeCard(code: Self.code, payload: Self.payload, status: .changed) {} onMarkVerified: {}
                .frame(width: Self.width)
        case .fileCard, .fileCardOnDevice:
            FileCard(
                Self.fileName,
                detail: Self.fileDetail,
                systemImage: "doc.richtext",
                transfer: sample == .fileCard ? .notStarted(byteCount: 2_400_000) : .complete,
                onOpen: Self.nothing
            )
            .frame(width: Self.width)
        case .pollCard, .pollCardResults:
            let hasResults = sample == .pollCardResults
            PollCard(
                Self.pollQuestion,
                options: Self.pollOptions(hasResults: hasResults),
                total: hasResults ? 4 : 0,
                allowsMultiple: hasResults,
                voters: hasResults ? ["station": Self.voters] : [:],
                onVote: Self.vote,
                onViewVotes: hasResults ? Self.nothing : nil
            )
            .frame(width: Self.width)
        case .pollCardInBubble:
            Bubble(side: .trailing, date: Self.sent, status: .read) {
                PollCard(
                    Self.pollQuestion,
                    options: Self.pollOptions(hasResults: true),
                    total: 4,
                    allowsMultiple: true,
                    voters: ["station": Self.voters],
                    on: .outgoingBubble,
                    onVote: Self.vote,
                    onViewVotes: Self.nothing
                )
            }
            .frame(width: Self.width)
        case .locationCard:
            LocationCard(Self.place, onOpen: Self.nothing)
                .frame(width: Self.width)
        case .locationCardLive:
            LocationCard(
                Self.place,
                sharing: .live(until: .now.addingTimeInterval(45 * 60), updated: .now.addingTimeInterval(-120)),
                sharer: Avatar("Asha Rao", size: .small),
                onOpen: Self.nothing,
                onStop: Self.nothing
            )
            .frame(width: Self.width)
        case .locationCardCourier:
            LocationCard(
                PlaceSummary(id: "order", name: Text(verbatim: "Your order"), systemImage: "bag"),
                sharing: .courier(arrival: .now.addingTimeInterval(20 * 60)...(.now.addingTimeInterval(80 * 60))),
                status: Text(verbatim: "3 stops away"),
                onOpen: Self.nothing
            )
            .frame(width: Self.width)
        }
    }
}
