import SwiftUI

/// The samples of the components about people's profiles and the requests between them: a request's action bar and
/// its row.
enum ProfileSample: String, CaseIterable {
    case requestActionBarNotSent
    case requestActionBarReceived
    case requestActionBarSent
    case requestActionBarAccepted
    case requestRowReceived
    case requestRowSent
}

/// One of the profile samples, drawn with the theme above it.
struct ProfileSampleView: View {
    let sample: ProfileSample

    private static let barWidth: CGFloat = 360
    /// Monday, 30 November 2026: a fixed time, so the samples draw the same each time.
    private static let moment = Date(timeIntervalSince1970: 1_796_000_000)
    /// A person with a photo check and no photo, so the sample needs no loader.
    private static let asha = ProfileSummary(id: "sample", name: "Asha", age: 29, verifications: [.photo])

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
        }
    }
}
