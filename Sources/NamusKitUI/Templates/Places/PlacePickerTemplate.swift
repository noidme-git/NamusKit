import NamusKitCore
import SwiftUI

/// The screen where people pick a place to send, or share where they are for a while: the app's map above, and a panel
/// of places under it.
///
/// The app's map fills the top of the screen; live maps stay in the app. Over its trailing corner, where the app can
/// recentre the map, the template draws a button named "Show My Location". Under the map, on the theme's sheet
/// surface, a panel takes the theme's share of the screen, half in the standard layout, as a sheet's medium height
/// does, and more at accessibility text sizes, so its rows, grown with the text, still show more than one at a time:
/// the app's search, then its current-location row and the places nearby. While people search, the panel takes the
/// whole screen, as a sheet's large height does, and shows the app's completions in place of the nearby places; the
/// map stays where it is, folded away under the panel, so the app's live map is never built again and keeps its
/// camera and what people chose on it. The app's bar is pinned at the bottom. Each part is a slot the app fills or
/// leaves out:
///
/// - `map`: the app's map, such as a `Map` showing the place chosen.
/// - `search`: the app's search, such as a ``SearchField``, at the top of the panel.
/// - `completions`: the places that match what people typed, shown while `isSearching`, given a ``PlacePickerProxy``.
/// - `currentLocation`: a row that sends where people are now, given the proxy.
/// - `places`: the places nearby, such as ``PlaceRow``s, given the proxy, whose ``PlacePickerProxy/choose(_:in:)``
///   writes each place people choose, by its list and its position in it.
/// - `bar`: what people do with the place, pinned at the bottom: send it, or share where they are live for a length of
///   time, given the proxy, whose ``PlacePickerProxy/chooseLiveLength(_:)`` writes each length people choose.
/// - `recentre`: the app's recentring of its map on where people are; without it, no button.
///
/// ```swift
/// PlacePickerTemplate(isSearching: !query.isEmpty) {
///     Map(position: $camera)
/// } search: {
///     SearchField("Search for a place", text: $query)
/// } completions: { picker in
///     ForEach(Array(matches.enumerated()), id: \.element.id) { index, match in
///         PlaceRow(match.name, address: Text(match.address), index: index) {
///             picker.choose(index, in: .completions)
///         }
///     }
/// } currentLocation: { picker in
///     Button("Send Your Current Location") { picker.choose(0, in: .current) }
/// } places: { picker in
///     ForEach(Array(nearby.enumerated()), id: \.element.id) { index, place in
///         PlaceRow(place.name, address: Text(place.address), index: index) {
///             picker.choose(index, in: .nearby)
///         }
///     }
/// } bar: { picker in
///     LiveLengthBar(lengths) { picker.chooseLiveLength($0) }
/// } recentre: {
///     camera = .userLocation(fallback: .automatic)
/// } choose: { list, index in
///     send(place(in: list, at: index))
/// } chooseLiveLength: { index in
///     shareLive(for: lengths[index])
/// }
/// ```
///
/// VoiceOver reads the template as a container: the map, "Show My Location", the panel's search and rows, and the
/// bar; while people search, the folded map is skipped. The template writes to the log under
/// "ui.place-picker-template": at notice when it appears and goes, and at info each place people choose, by its list
/// and its position in it from 0, each live length, by its position, and each recentre. Never a place, its
/// coordinates, its distance, what people typed or the app's words. The rows and the search write their own, as a
/// ``PlaceRow`` and a ``SearchField`` do.
///
/// Don't use it to show where a place is, which is a detail screen with the app's map, or to browse places, which is a
/// list.
///
/// - Made of: the template frame, the app's map with an ``IconButton`` to recentre it, and a panel on the theme's
///   sheet surface whose height follows the theme's standard motion.
/// - Used by: an app's send-a-location and share-live-location screens, and its meeting-point pickers.
public struct PlacePickerTemplate<
    Map: View, Search: View, Completions: View, CurrentLocation: View, Places: View, Bar: View
>: View {
    private let isSearching: Bool
    private let map: Map
    private let search: Search
    private let completions: (PlacePickerProxy) -> Completions
    private let currentLocation: (PlacePickerProxy) -> CurrentLocation
    private let places: (PlacePickerProxy) -> Places
    private let bar: (PlacePickerProxy) -> Bar
    private let recentre: (@MainActor () -> Void)?
    private let choose: @MainActor (PlacePickerList, Int) -> Void
    private let chooseLiveLength: @MainActor (Int) -> Void

    /// Creates a place picker.
    ///
    /// - Parameters:
    ///   - isSearching: Whether people are searching, such as while the app's search has words: the panel takes the
    ///     screen, over the folded map, and shows the completions. False by default.
    ///   - map: The app's map, above the panel.
    ///   - search: The app's search, at the top of the panel; none by default.
    ///   - completions: The places that match the search, built with the proxy; none by default.
    ///   - currentLocation: A row that sends where people are now, built with the proxy; none by default.
    ///   - places: The places nearby, built with the proxy; none by default.
    ///   - bar: What people do with the place, pinned at the bottom, built with the proxy, which draws its own
    ///     surface, as an ``ActionBar`` does; none by default.
    ///   - recentre: The app's recentring of its map; none by default, for no button.
    ///   - choose: The app's choice of the place at a position in one of the lists, as the proxy asks; nothing by
    ///     default.
    ///   - chooseLiveLength: The app's choice of the live length at a position, as the proxy asks; nothing by default.
    public init(
        isSearching: Bool = false,
        @ViewBuilder map: () -> Map,
        @ViewBuilder search: () -> Search = { EmptyView() },
        @ViewBuilder completions: @escaping (PlacePickerProxy) -> Completions = { _ in EmptyView() },
        @ViewBuilder currentLocation: @escaping (PlacePickerProxy) -> CurrentLocation = { _ in EmptyView() },
        @ViewBuilder places: @escaping (PlacePickerProxy) -> Places = { _ in EmptyView() },
        @ViewBuilder bar: @escaping (PlacePickerProxy) -> Bar = { _ in EmptyView() },
        recentre: (@MainActor () -> Void)? = nil,
        choose: @escaping @MainActor (PlacePickerList, Int) -> Void = { _, _ in },
        chooseLiveLength: @escaping @MainActor (Int) -> Void = { _ in }
    ) {
        self.isSearching = isSearching
        self.map = map()
        self.search = search()
        self.completions = completions
        self.currentLocation = currentLocation
        self.places = places
        self.bar = bar
        self.recentre = recentre
        self.choose = choose
        self.chooseLiveLength = chooseLiveLength
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The place picker.
    public var body: some View {
        let events = PlacePickerTemplateEvents(log: log)
        let proxy = PlacePickerProxy(events: events, choose: choose, chooseLiveLength: chooseLiveLength)
        TemplateScreen(PlacePickerTemplateEvents.self) { arrangement in
            GeometryReader { geometry in
                VStack(spacing: 0) {
                    // Always drawn, folded away while people search, so the app's map is never built again.
                    mapArea(margin: arrangement.margin, events: events)
                        .frame(height: isSearching ? 0 : nil)
                        .opacity(isSearching ? 0 : 1)
                        .allowsHitTesting(!isSearching)
                        .viewAccessibility(PlacePickerTemplateLook.map(isShown: !isSearching))
                    panel(proxy, margin: arrangement.margin)
                        .frame(
                            height: PlacePickerTemplateLook.panelHeight(
                                in: geometry.size.height,
                                isSearching: isSearching,
                                share: theme.layout.panelShare(stacksContent: theme.stacksContent)
                            )
                        )
                }
            }
            .motion(.standard, value: isSearching)
        } bottom: {
            bar(proxy)
        }
    }

    /// The app's map, filling what the panel leaves, with the recentre button over its trailing corner where the app
    /// recentres.
    private func mapArea(margin: CGFloat, events: PlacePickerTemplateEvents) -> some View {
        map
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .overlay(alignment: .bottomTrailing) {
                if let recentre {
                    IconButton(PlacePickerTemplateLook.recentreWords, systemImage: "location.fill", style: .floating) {
                        PlacePickerTemplateLook.recentre(events: events, action: recentre)
                    }
                    .padding(margin)
                }
            }
    }

    /// The panel on the sheet surface: the search, then the completions while people search, or the current location
    /// and the places nearby.
    private func panel(_ proxy: PlacePickerProxy, margin: CGFloat) -> some View {
        VStack(spacing: 0) {
            if Search.self != EmptyView.self {
                search
                    .padding(.horizontal, margin)
                    .padding(.vertical, theme.spacing.small)
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    if isSearching {
                        completions(proxy)
                    } else {
                        currentLocation(proxy)
                        places(proxy)
                    }
                }
                .padding(.horizontal, margin)
            }
        }
        .frame(maxWidth: .infinity)
        .surface(.sheet)
    }
}

/// The list a place in a ``PlacePickerTemplate`` is chosen from, which the template writes beside the place's position
/// in it, so each list counts from 0.
public enum PlacePickerList: Sendable, Hashable, CaseIterable {
    /// The row that sends where people are now: its one place is at 0.
    case current
    /// The places nearby, shown while people aren't searching.
    case nearby
    /// The places that match what people typed, shown while they search.
    case completions
}

/// What a place picker's rows and bar act with: choosing a place, by its list and its position in it, or a live length,
/// which the template writes before the app's choice runs.
///
/// The template gives the slots one as it draws them.
@MainActor
public struct PlacePickerProxy {
    private let events: PlacePickerTemplateEvents
    private let choosePlace: @MainActor (PlacePickerList, Int) -> Void
    private let chooseLength: @MainActor (Int) -> Void

    /// A proxy writing to `events`, choosing places with `choose` and live lengths with `chooseLiveLength`.
    init(
        events: PlacePickerTemplateEvents,
        choose: @escaping @MainActor (PlacePickerList, Int) -> Void,
        chooseLiveLength: @escaping @MainActor (Int) -> Void
    ) {
        self.events = events
        choosePlace = choose
        chooseLength = chooseLiveLength
    }

    /// Chooses the place at `index` in `list`, its position among that list's rows from 0: writes both, then runs the
    /// app's choice.
    public func choose(_ index: Int, in list: PlacePickerList) {
        events.placeChosen(list, index: index)
        choosePlace(list, index)
    }

    /// Chooses the live length at `index`, its position among the lengths the app offers from 0: writes it, then runs
    /// the app's choice.
    public func chooseLiveLength(_ index: Int) {
        events.liveLengthChosen(index: index)
        chooseLength(index)
    }
}

/// A place picker's rules: how tall its panel is, what VoiceOver reads of its map, its recentre button's words, and
/// what recentring does. Pure value code, but for the events it's handed.
enum PlacePickerTemplateLook {
    /// The panel's height in a screen `height` points tall: all of it while people search, as a sheet's large height;
    /// else `share` of it, the theme's share for a panel, from 0 to 1.
    static func panelHeight(in height: CGFloat, isSearching: Bool, share: CGFloat) -> CGFloat {
        isSearching ? height : height * share
    }

    /// What VoiceOver reads of the map: the app's map and its button while it shows; nothing while it's folded away,
    /// as people search.
    static func map(isShown: Bool) -> ViewAccessibility {
        ViewAccessibility(isHidden: !isShown)
    }

    /// "Show My Location": the recentre button's name, which VoiceOver reads and Voice Control answers to.
    static var recentreWords: LocalizedStringResource {
        LocalizedStringResource(
            "place-picker-template.recentre",
            defaultValue: "Show My Location",
            bundle: #bundle,
            comment: "The name of a button over a map that moves the map back to where the person is now."
        )
    }

    /// People recentred the map: writes it to `events`, then runs the app's `action`.
    @MainActor
    static func recentre(events: PlacePickerTemplateEvents, action: @MainActor () -> Void) {
        events.recentred()
        action()
    }
}

/// What a place picker writes to the log, under "ui.place-picker-template", besides what every template writes: each
/// place chosen, by its list and position, each live length, by position, and each recentre. Never a place, its
/// coordinates or its distance.
struct PlacePickerTemplateEvents: TemplateEvents {
    /// The category a place picker writes under.
    static let category = "ui.place-picker-template"

    let log: Log

    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// People chose the place at `index` in `list`, from 0.
    func placeChosen(_ list: PlacePickerList, index: Int) {
        log.info("placeChosen list=\(name: list) index=\(index)")
    }

    /// People chose the live length at `index`, from 0.
    func liveLengthChosen(index: Int) {
        log.info("liveLengthChosen index=\(index)")
    }

    /// People recentred the map on where they are.
    func recentred() {
        log.info("recentred")
    }
}
