import NamusKitUI
import SwiftUI

/// The samples of the components a call and a contact's page are made of: action tiles, a call's header, a calls
/// list's rows, a person's tile in a call, a call's controls, and a call's grid of people.
enum CallSample: String, CaseIterable {
    case actionTiles
    case actionTilesToggled
    case actionTileSquare
    case actionTilePlain
    case actionTileBadged
    case actionTileProgress
    case actionTileDisabled
    case actionTileImage
    case callHeaderRinging
    case callHeaderConnected
    case callHeaderEnded
    case callRowMissed
    case callRowOutgoing
    case callRowRepeated
    case participantTile
    case participantTileVideoOff
    case callControls
    case callControlsRinging
    case callControlsOverVideo
    case participantGridOneToOne
    case participantGrid
    case participantGridFocused
}

/// One of the call samples, drawn with the theme above it.
struct CallSampleView: View {
    let sample: CallSample

    @Environment(\.resolvedTheme) private var theme
    @State private var loader = SampleImageLoader()

    // The samples' words are shown as they are, so they never reach the kit's String Catalog.
    private static let name = "Ada Lovelace"
    /// Monday, 30 November 2026, 00:53 UTC: a fixed moment, so the dated samples draw the same each time.
    private static let moment = Date(timeIntervalSince1970: 1_796_000_000)
    private static let width: CGFloat = 320
    /// The people in the grid's samples, besides you.
    private static let people = ["Ada Lovelace", "Grace Hopper", "Katherine Johnson", "Alan Turing", "Mary Jackson"]
        .map(SamplePerson.init)

    var body: some View {
        switch sample {
        case .actionTiles:
            HStack(spacing: theme.spacing.medium) {
                ActionTile(Text(verbatim: "Audio"), systemImage: "phone.fill") {}
                ActionTile(Text(verbatim: "Video"), systemImage: "video.fill") {}
                ActionTile(Text(verbatim: "Search"), systemImage: "magnifyingglass") {}
            }
        case .actionTilesToggled:
            HStack(spacing: theme.spacing.medium) {
                ActionTile(Text(verbatim: "Mute"), systemImage: "mic.slash.fill", isOn: .constant(true))
                ActionTile(Text(verbatim: "Speaker"), systemImage: "speaker.wave.2.fill", isOn: .constant(false))
            }
        case .actionTileSquare:
            ActionTile(Text(verbatim: "Photos"), systemImage: "photo.on.rectangle", style: .square) {}
        case .actionTilePlain:
            ActionTile(Text(verbatim: "7-day return"), systemImage: "arrow.uturn.backward", style: .plain) {}
        case .actionTileBadged:
            ActionTile(Text(verbatim: "Media"), systemImage: "photo", badgeCount: 3) {}
        case .actionTileProgress:
            ActionTile(Text(verbatim: "Boost"), systemImage: "bolt.fill", progress: 0.4) {}
        case .actionTileDisabled:
            ActionTile(Text(verbatim: "Video"), systemImage: "video.fill", isOn: .constant(false))
                .disabled(true)
        case .actionTileImage:
            // A service's logo, once the loader has it; the symbol until then.
            ActionTile(Text(verbatim: "Pay"), image: ImageReference(id: "sample-logo"), systemImage: "creditcard") {}
                .imageLoader(loader)
        case .callHeaderRinging:
            CallHeader(Self.name, status: Text(verbatim: "Ringing…"))
                .frame(width: Self.width)
        case .callHeaderConnected:
            CallHeader(
                Self.name,
                connectedSince: Self.moment,
                endedAt: Self.moment.addingTimeInterval(272),
                note: Label { Text(verbatim: "End-to-end encrypted") } icon: { Image(systemName: "lock.fill") }
            )
            .frame(width: Self.width)
        case .callHeaderEnded:
            CallHeader(
                Self.name,
                status: Text(verbatim: "Call ended"),
                connectedSince: Self.moment,
                endedAt: Self.moment.addingTimeInterval(90)
            )
            .frame(width: Self.width)
        case .callRowMissed:
            callRow(CallSummary(id: "1", name: Self.name, direction: .incoming, hasVideo: true, outcome: .missed,
                                date: Self.moment))
        case .callRowOutgoing:
            callRow(CallSummary(id: "2", name: Self.name, direction: .outgoing, outcome: .answered,
                                date: Self.moment, duration: .seconds(272)))
        case .callRowRepeated:
            callRow(CallSummary(id: "3", name: Self.name, direction: .incoming, outcome: .missed, callCount: 3,
                                date: Self.moment))
        case .participantTile:
            ParticipantTile(Self.name, video: .on, isSpeaking: true, isPinned: true) {
                MediaBackdrop { Color.clear }
            }
            .frame(width: 160, height: 220)
        case .participantTileVideoOff:
            ParticipantTile(Self.name, isMuted: true)
                .frame(width: 160, height: 220)
        case .callControls:
            CallControls(
                [.init(.mute, isOn: true), .init(.speaker), .init(.camera), .init(.addParticipant, isEnabled: false),
                 .init(.end)]
            ) { _ in }
            .frame(width: Self.width)
        case .callControlsRinging:
            CallControls([.init(.decline), .init(.answer)]) { _ in }
                .frame(width: Self.width)
        case .callControlsOverVideo:
            MediaBackdrop {
                CallControls(
                    [.init(.mute), .init(.speaker), .init(.camera, isOn: true), .init(.flipCamera), .init(.end)],
                    audioOutputs: [
                        .init(id: "phone", title: Text(verbatim: "Phone"), systemImage: "iphone"),
                        .init(id: "headphones", title: Text(verbatim: "Headphones"), systemImage: "headphones",
                              isChosen: true)
                    ],
                    backdrop: .media
                ) { _ in }
            }
            .frame(width: Self.width)
        case .participantGridOneToOne:
            grid(1)
        case .participantGrid:
            grid(5)
        case .participantGridFocused:
            grid(4, focused: Self.people[1].id)
        }
    }

    /// A call's grid of the first `count` people and you, with the one whose id is `focused` large, as tall as half a
    /// phone.
    private func grid(_ count: Int, focused: String? = nil) -> some View {
        ParticipantGrid(Array(Self.people.prefix(count)), you: SamplePerson(id: "You"), focused: .constant(focused)) {
            ParticipantTile($0.id, isPinned: $0.id == focused)
        }
        .frame(width: Self.width, height: 420)
    }

    /// A row for `call`, as wide as a calls list.
    private func callRow(_ call: CallSummary) -> some View {
        CallRow(call, onCall: {}, onInfo: {})
            .frame(width: Self.width)
    }
}

/// A person in the grid's samples, known by their name.
private struct SamplePerson: Identifiable {
    let id: String
}
