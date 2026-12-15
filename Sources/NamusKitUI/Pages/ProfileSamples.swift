import SwiftUI

/// The samples of the components about people's profiles and the requests between them: a request's action bar.
enum ProfileSample: String, CaseIterable {
    case requestActionBarNotSent
    case requestActionBarReceived
    case requestActionBarSent
    case requestActionBarAccepted
}

/// One of the profile samples, drawn with the theme above it.
struct ProfileSampleView: View {
    let sample: ProfileSample

    private static let barWidth: CGFloat = 360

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
        }
    }
}
