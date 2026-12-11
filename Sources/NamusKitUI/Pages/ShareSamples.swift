import SwiftUI

/// The samples of the molecules and organisms for what people share or check with each other: a place, a contact
/// someone shared and a security code two people compare.
enum ShareSample: String, CaseIterable {
    case placeRow
    case placeRowCurrentLocation
    case sharedContactCard
    case sharedContactCardKnown
    case sharedContactCardYou
    case securityCodeCard
    case securityCodeCardVerified
    case securityCodeCardChanged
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
            SharedContactCard("Asha Rao", subtitle: Text(verbatim: "+91 98765 43210"), relation: .unknown) {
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
        }
    }
}
