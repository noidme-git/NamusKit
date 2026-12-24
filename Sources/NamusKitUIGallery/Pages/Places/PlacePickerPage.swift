import Foundation
import NamusKitUI
import SwiftUI

/// The states the place picker is shown in: where the person is, chosen first, over the places nearby; a place nearby
/// chosen; sharing where the person is live, choosing for how long; searching, with the matches; and a search that
/// matches nothing.
enum PlacePickerState: PageState {
    case nearby
    case placeChosen
    case liveSharing
    case searching
    case noResults

    static let gallery = PlacePickerState.nearby
}

/// How long a live location may be shared for, as the picker offers it.
struct LiveLength: Identifiable, Equatable {
    /// Its place among the lengths offered.
    let id: Int
    /// How long it runs.
    let duration: Duration
    /// What it says.
    let words: String
}

/// Picking a place to send, or sharing where the person is for a while, as the page keeps it: what's typed, the place
/// chosen, where the map is, and whether the person is choosing how long to share live. Where the person is comes
/// chosen first; a row or a search's match chooses a place and moves the map to it, and a match ends the search;
/// recentring moves the map back, not the choice. Sharing live starts at the shortest length.
struct PlacePicker: Equatable {
    /// The lengths a live location may be shared for: 15 minutes, an hour, or 8 hours.
    static let lengths = [
        LiveLength(id: 0, duration: .seconds(15 * 60), words: "15 minutes"),
        LiveLength(id: 1, duration: .seconds(60 * 60), words: "1 hour"),
        LiveLength(id: 2, duration: .seconds(8 * 60 * 60), words: "8 hours")
    ]

    /// What the person typed to search.
    var query = ""
    /// The place chosen.
    private(set) var chosen = SamplePlaces.here
    /// The place the map shows; nil for where the person is.
    private var mapPlace: SamplePlace?
    /// Whether the person is choosing how long to share where they are.
    private(set) var isChoosingLength = false
    /// The length chosen, by its place among ``lengths``.
    var lengthIndex = 0

    /// The picker in `state`.
    init(_ state: PlacePickerState) {
        switch state {
        case .nearby:
            break
        case .placeChosen:
            choose(1, in: .nearby)
        case .liveSharing:
            shareLive()
            lengthIndex = 1
        case .searching:
            query = "lib"
        case .noResults:
            query = "Observatory"
        }
    }

    /// The places nearby, the nearest first, under where the person is.
    var nearby: [SamplePlace] {
        SamplePlaces.nearby
    }

    /// Whether the person is searching: they typed more than spaces.
    var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// The places whose names hold what the person typed, nearby or further off; none while they aren't searching.
    var completions: [SamplePlace] {
        let words = query.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return [] }
        return (SamplePlaces.nearby + SamplePlaces.elsewhere).filter { $0.name.localizedStandardContains(words) }
    }

    /// The picture of the app's map, on the place it shows.
    var mapImage: ImageReference {
        ImageReference(id: "map-\((mapPlace ?? SamplePlaces.here).id)")
    }

    /// What the send button says: where the person is, or the place chosen.
    var sendWords: String {
        chosen == SamplePlaces.here ? "Send Your Location" : "Send This Place"
    }

    /// Chooses the place at `index` in `list`, as the template gives a choice: where the person is; a place nearby;
    /// or a match, which ends the search. The map moves to it.
    mutating func choose(_ index: Int, in list: PlacePickerList) {
        switch list {
        case .current:
            chosen = SamplePlaces.here
        case .nearby:
            guard nearby.indices.contains(index) else { return }
            chosen = nearby[index]
        case .completions:
            let matches = completions
            guard matches.indices.contains(index) else { return }
            chosen = matches[index]
            query = ""
        }
        mapPlace = chosen
    }

    /// Moves the map back to where the person is, leaving the choice as it is.
    mutating func recentre() {
        mapPlace = nil
    }

    /// Starts choosing how long to share where the person is, from the shortest.
    mutating func shareLive() {
        isChoosingLength = true
        lengthIndex = 0
    }

    /// Goes back to sending a place.
    mutating func stopChoosingLength() {
        isChoosingLength = false
    }

    /// What goes into the conversation at `date`: where the person is, live until the length chosen runs out, or the
    /// place chosen.
    func content(at date: Date) -> SampleMessageContent {
        guard isChoosingLength, Self.lengths.indices.contains(lengthIndex) else {
            return .place(name: chosen.name, address: chosen.address)
        }
        let seconds = TimeInterval(Self.lengths[lengthIndex].duration.components.seconds)
        return .liveLocation(until: date.addingTimeInterval(seconds), updated: date)
    }
}

/// Picking a place to send, or sharing where the person is for a while: the app's map, on the place chosen; the
/// search; where the person is, then the places nearby, each with how far and its address, the one chosen ticked; the
/// matches while searching; and the bar, which sends the place, or shares where the person is live for the length
/// chosen. Live maps stay in the app: a picture of the map stands in for it.
///
/// It fills the place-picker template with a ``LoadedImage`` for the map, a ``SearchField``, ``PlaceRow``s, a
/// ``ChoiceGroup`` of lengths, and an ``ActionBar``.
struct PlacePickerPage: View {
    @State private var picker: PlacePicker
    private let onSend: (SampleMessageContent) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.resolvedTheme) private var theme

    /// The picker in `state`. The state sets the page up once, as it opens; the shell draws a state it switches to
    /// afresh, with `.id(state)`.
    init(state: PlacePickerState) {
        _picker = State(initialValue: PlacePicker(state))
        onSend = { _ in }
    }

    /// The picker as a conversation opens it, handing what goes to the conversation through `onSend`.
    init(onSend: @escaping (SampleMessageContent) -> Void) {
        _picker = State(initialValue: PlacePicker(.nearby))
        self.onSend = onSend
    }

    var body: some View {
        PlacePickerTemplate(isSearching: picker.isSearching) {
            LoadedImage(picker.mapImage)
        } search: {
            SearchField(String("Search for a place"), text: $picker.query)
        } completions: { proxy in
            let matches = picker.completions
            if matches.isEmpty {
                Text(verbatim: "No places match your search.")
                    .textRole(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ForEach(matches.enumerated(), id: \.element.id) { index, place in
                    row(place, index: index) { proxy.choose(index, in: .completions) }
                }
            }
        } currentLocation: { proxy in
            let here = SamplePlaces.here
            PlaceRow(
                here.name,
                address: Text(verbatim: here.address),
                index: 0,
                isCurrentLocation: true,
                isChosen: picker.chosen == here
            ) {
                proxy.choose(0, in: .current)
            }
        } places: { proxy in
            ForEach(picker.nearby.enumerated(), id: \.element.id) { index, place in
                row(place, index: index) { proxy.choose(index, in: .nearby) }
            }
        } bar: { proxy in
            bar(proxy)
        } recentre: {
            picker.recentre()
        } choose: { list, index in
            picker.choose(index, in: list)
        } chooseLiveLength: { index in
            picker.lengthIndex = index
        }
        .navigationTitle(Text(verbatim: "Send Location"))
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(String("Cancel")) { dismiss() }
            }
        }
    }

    /// The row of `place` at `index`, ticked while it's chosen.
    private func row(_ place: SamplePlace, index: Int, choose: @escaping () -> Void) -> PlaceRow {
        PlaceRow(
            place.name,
            address: Text(verbatim: place.address),
            distance: place.distance,
            systemImage: place.systemImage,
            index: index,
            isChosen: picker.chosen == place,
            onChoose: choose
        )
    }

    /// Send, and Share Live Location; or, while choosing how long, the lengths, Share and Cancel.
    @ViewBuilder
    private func bar(_ proxy: PlacePickerProxy) -> some View {
        if picker.isChoosingLength {
            VStack(spacing: theme.spacing.small) {
                ChoiceGroup(
                    String("Share live location for"),
                    options: PlacePicker.lengths,
                    selection: Binding { picker.lengthIndex } set: { index in
                        if let index {
                            proxy.chooseLiveLength(index)
                        }
                    }
                ) { length in
                    Text(verbatim: length.words)
                }
                ActionBar(
                    primary: BarAction(Text(verbatim: "Share Live Location"), systemImage: "location.fill") {
                        send()
                    },
                    secondary: BarAction(Text(verbatim: "Cancel")) { picker.stopChoosingLength() }
                )
            }
        } else {
            ActionBar(
                primary: BarAction(Text(verbatim: picker.sendWords), systemImage: "paperplane.fill") { send() },
                secondary: BarAction(Text(verbatim: "Share Live Location"), systemImage: "location") {
                    picker.shareLive()
                }
            )
        }
    }

    /// Hands what goes to the conversation, and closes.
    private func send() {
        onSend(picker.content(at: .now))
        dismiss()
    }
}

#Preview("Place picker") {
    PagePreview(.placePicker) { (state: PlacePickerState) in
        PlacePickerPage(state: state)
    }
}
