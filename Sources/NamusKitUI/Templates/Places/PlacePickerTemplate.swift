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
/// camera and what people chose on it. The map keeps the room its recentre button needs, however little the panel and
/// the bar leave it, and at accessibility text sizes the search scrolls with the places, so a short panel never draws
/// it over the map. The app's bar is pinned at the bottom. Each part is a slot the app fills or leaves out:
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
/// Where people pick a place by moving the map rather than from a list, the app gives `pinMoved`: a pin stands fixed
/// at the centre of its map, the kit's map pin, and people move the map under it. The map is given the proxy, so
/// as the app's map comes to rest the app calls ``PlacePickerProxy/movePin()``, which writes it and runs
/// `pinMoved`, where the app reads its own map's centre and names the place in its address line. The kit never reads
/// the centre, and the pin stays still as the map moves.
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
/// ```swift
/// PlacePickerTemplate { picker in
///     Map(position: $camera)
///         .onMapCameraChange(frequency: .onEnd) { context in
///             centre = context.region.center
///             picker.movePin()
///         }
/// } bar: { _ in
///     ActionBar(primary: BarAction("Deliver Here") { confirm(centre) })
/// } pinMoved: {
///     lookUpAddress(of: centre)
/// }
/// ```
///
/// VoiceOver reads the template as a container: the map, "Show My Location", the panel's search and rows, and the
/// bar; while people search, the folded map is skipped. It skips the pin, as the app's address line says where it
/// stands. The template writes to the log under "ui.place-picker-template": at notice when it appears and goes, and at
/// info each place people choose, by its list and its position in it from 0, each live length, by its position, each
/// recentre and each time the map comes to rest under the pin. Never a place, its coordinates, its distance, what
/// people typed or the app's words. The rows and the search write their own, as a
/// ``PlaceRow`` and a ``SearchField`` do.
///
/// Don't use it to show where a place is, which is a detail screen with the app's map, or to browse places, which is a
/// list.
///
/// - Made of: the template frame, the app's map with an ``IconButton`` to recentre it and the kit's map pin at its
///   centre where the app gives `pinMoved`, and a panel on the theme's sheet surface whose height follows the
///   theme's standard motion.
/// - Used by: an app's send-a-location and share-live-location screens, and its meeting-point pickers.
public struct PlacePickerTemplate<
    Map: View, Search: View, Completions: View, CurrentLocation: View, Places: View, Bar: View
>: View {
    private let isSearching: Bool
    private let map: (PlacePickerProxy) -> Map
    private let search: Search
    private let completions: (PlacePickerProxy) -> Completions
    private let currentLocation: (PlacePickerProxy) -> CurrentLocation
    private let places: (PlacePickerProxy) -> Places
    private let bar: (PlacePickerProxy) -> Bar
    private let recentre: (@MainActor () -> Void)?
    private let choose: @MainActor (PlacePickerList, Int) -> Void
    private let chooseLiveLength: @MainActor (Int) -> Void
    private let pinMoved: (@MainActor () -> Void)?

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
        let built = map()
        self.init(
            isSearching: isSearching,
            map: { _ in built },
            search: search(),
            slots: PlacePickerSlots(
                completions: completions,
                currentLocation: currentLocation,
                places: places,
                bar: bar
            ),
            recentre: recentre,
            choose: choose,
            chooseLiveLength: chooseLiveLength,
            pinMoved: nil
        )
    }

    /// Creates a place picker whose place is where the centre of the app's map is: a pin fixed at the centre, which
    /// people move the map under.
    ///
    /// - Parameters:
    ///   - isSearching: Whether people are searching, such as while the app's search has words: the panel takes the
    ///     screen, over the folded map and its pin, and shows the completions. False by default.
    ///   - map: The app's map, above the panel, built with the proxy, whose ``PlacePickerProxy/movePin()`` the map
    ///     calls as it comes to rest.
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
    ///   - pinMoved: The app's answer to its map coming to rest under the pin, as the proxy asks, such as naming the
    ///     place at the map's centre in its address line.
    public init(
        isSearching: Bool = false,
        @ViewBuilder map: @escaping (PlacePickerProxy) -> Map,
        @ViewBuilder search: () -> Search = { EmptyView() },
        @ViewBuilder completions: @escaping (PlacePickerProxy) -> Completions = { _ in EmptyView() },
        @ViewBuilder currentLocation: @escaping (PlacePickerProxy) -> CurrentLocation = { _ in EmptyView() },
        @ViewBuilder places: @escaping (PlacePickerProxy) -> Places = { _ in EmptyView() },
        @ViewBuilder bar: @escaping (PlacePickerProxy) -> Bar = { _ in EmptyView() },
        recentre: (@MainActor () -> Void)? = nil,
        choose: @escaping @MainActor (PlacePickerList, Int) -> Void = { _, _ in },
        chooseLiveLength: @escaping @MainActor (Int) -> Void = { _ in },
        pinMoved: @escaping @MainActor () -> Void
    ) {
        self.init(
            isSearching: isSearching,
            map: map,
            search: search(),
            slots: PlacePickerSlots(
                completions: completions,
                currentLocation: currentLocation,
                places: places,
                bar: bar
            ),
            recentre: recentre,
            choose: choose,
            chooseLiveLength: chooseLiveLength,
            pinMoved: pinMoved
        )
    }

    /// A place picker of the parts both public forms give.
    private init(
        isSearching: Bool,
        map: @escaping (PlacePickerProxy) -> Map,
        search: Search,
        slots: PlacePickerSlots<Completions, CurrentLocation, Places, Bar>,
        recentre: (@MainActor () -> Void)?,
        choose: @escaping @MainActor (PlacePickerList, Int) -> Void,
        chooseLiveLength: @escaping @MainActor (Int) -> Void,
        pinMoved: (@MainActor () -> Void)?
    ) {
        self.isSearching = isSearching
        self.map = map
        self.search = search
        completions = slots.completions
        currentLocation = slots.currentLocation
        places = slots.places
        bar = slots.bar
        self.recentre = recentre
        self.choose = choose
        self.chooseLiveLength = chooseLiveLength
        self.pinMoved = pinMoved
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    /// How tall the recentre button is with its margin round it, as last laid out: the least the map keeps.
    @State private var recentreRoom: CGFloat = 0

    /// The place picker.
    public var body: some View {
        let events = PlacePickerTemplateEvents(log: log)
        let proxy = PlacePickerProxy(
            events: events,
            choose: choose,
            chooseLiveLength: chooseLiveLength,
            pinMoved: pinMoved
        )
        TemplateScreen(PlacePickerTemplateEvents.self) { arrangement in
            GeometryReader { geometry in
                VStack(spacing: 0) {
                    // Always drawn, folded away while people search, so the app's map is never built again.
                    mapArea(proxy, margin: arrangement.margin, events: events)
                        .frame(height: isSearching ? 0 : nil)
                        .opacity(isSearching ? 0 : 1)
                        .allowsHitTesting(!isSearching)
                        .viewAccessibility(PlacePickerTemplateLook.map(isShown: !isSearching))
                    panel(proxy, margin: arrangement.margin)
                        .frame(
                            height: PlacePickerTemplateLook.panelHeight(
                                in: geometry.size.height,
                                isSearching: isSearching,
                                share: theme.layout.panelShare(stacksContent: theme.stacksContent),
                                mapKeeps: recentre == nil ? 0 : recentreRoom
                            )
                        )
                }
            }
            .motion(.standard, value: isSearching)
        } bottom: {
            bar(proxy)
        }
    }

    /// The app's map, filling what the panel leaves, with the pin at its centre where the app gave `pinMoved`, and the
    /// recentre button over its trailing corner where the app recentres.
    private func mapArea(
        _ proxy: PlacePickerProxy,
        margin: CGFloat,
        events: PlacePickerTemplateEvents
    ) -> some View {
        map(proxy)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .overlay {
                if pinMoved != nil {
                    // Fixed: the map moves under it, and taps and drags reach the map through it.
                    MapPin(symbol: PlaceRowLook.pinSymbol)
                        .allowsHitTesting(false)
                        .viewAccessibility(PlacePickerTemplateLook.pinAccessibility)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if let recentre {
                    IconButton(PlacePickerTemplateLook.recentreWords, systemImage: "location.fill", style: .floating) {
                        PlacePickerTemplateLook.recentre(events: events, action: recentre)
                    }
                    .padding(margin)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        recentreRoom = height
                    }
                }
            }
    }

    /// The panel on the sheet surface: the search, then the completions while people search, or the current location
    /// and the places nearby.
    private func panel(_ proxy: PlacePickerProxy, margin: CGFloat) -> some View {
        // At accessibility text sizes the search scrolls with the places, so a panel shorter than it never draws it
        // over the map. Outside the lazy stack, which sizes from its first row.
        let scrollsSearch = theme.stacksContent
        return VStack(spacing: 0) {
            if !scrollsSearch {
                searchRow(margin: margin)
            }
            ScrollView {
                VStack(spacing: 0) {
                    if scrollsSearch {
                        searchRow(margin: margin)
                    }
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
        }
        .frame(maxWidth: .infinity)
        .surface(.sheet)
    }

    /// The app's search, at the margins, with the theme's small space above and below it.
    private func searchRow(margin: CGFloat) -> some View {
        search
            .padding(.horizontal, margin)
            .padding(.vertical, theme.spacing.small)
    }
}

/// The slots a place picker builds with its proxy, as the app gives them.
private struct PlacePickerSlots<Completions: View, CurrentLocation: View, Places: View, Bar: View> {
    let completions: (PlacePickerProxy) -> Completions
    let currentLocation: (PlacePickerProxy) -> CurrentLocation
    let places: (PlacePickerProxy) -> Places
    let bar: (PlacePickerProxy) -> Bar
}
