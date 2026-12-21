import NamusKitCore
import SwiftUI

/// A place someone shared in a conversation, once or live as they move, or someone on their way with something, such
/// as a courier with an order: a snapshot of the map the app made, with a pin in its middle, the place's name and
/// address, and, for a live location, until when it moves and when it last did; for a courier, the app's words for
/// where they are, then when they're expected.
///
/// The app passes the place as a ``PlaceSummary``, with the snapshot it made; the kit draws no live map and is given no
/// coordinates. Where the app gives the face of who's sharing, it's the pin, as a live location shows whose it is; else
/// the place's symbol is, over the map on the theme's surface over media, so it shows on any map. A tap opens the
/// place through the app, such as on its map. A live location turns ended at its end by itself, and the app can end it
/// sooner. On one's own live location, the app gives `onStop`, and Stop sharing shows under it while it's live. A
/// courier's card says where they are in the app's own words, such as "3 stops away", "Nearby" or "Arrived", and when
/// they're expected: the hours, "2:00 – 3:00 pm", for a window that day, else its days, "Tomorrow"; it never shows
/// Stop sharing. The card draws on the surface it sits on, such as a ``Bubble``'s, and has none of its own.
///
/// ```swift
/// LocationCard(message.place, sharing: .live(until: share.end, updated: share.lastMove)) {
///     openMap(message.place.id)
/// } onStop: {
///     stopSharing()
/// }
/// ```
///
/// - States: a place; a live location, with Stop sharing on one's own; a live location that has ended; a courier on
///   the way, nearby, or arrived, as the app's words say, with or without a window. With or without a snapshot, the
///   pin then leading the name.
/// - Interactions: a tap on the card, or VoiceOver's activation of it, runs `onOpen`; Stop sharing runs `onStop`.
///
/// VoiceOver reads the card as one button by the place's name, with whose location it is, where the app gives the
/// sharer, its address and where a live location stands as its value, "Corner Café, Asha Rao, 12 Market Road, Live
/// until 15:30, Updated 2 min. ago", or for a courier the app's words then the window, "Your order, 3 stops away,
/// 2:00 – 3:00 pm"; Voice Control answers to the name.
/// Stop sharing follows as its own button. Times are in the person's locale and time zone, and how long ago it moved
/// updates once a minute without announcing it. Every line wraps and grows with Dynamic Type, and it mirrors in
/// right-to-left languages. The space between its parts comes from ``LocationCardTokens``.
///
/// It writes to the log under "ui.location-card": at debug where its sharing stands as it appears and as that
/// changes, `courier` for a courier; at info each tap that opens it, and Stop sharing. Never the place's name or
/// address, the app's words, a time, a distance, or where anyone is.
///
/// Don't use it to pick a place from a list, which is a ``PlaceRow``, or to show a live map: the app keeps that.
///
/// - Made of: a ``LoadedImage`` of the snapshot with an ``Icon`` on the surface over media, or the sharer's ``Avatar``,
///   over it, the name and the address in text roles, a `Label` in the ``CaptionLabelStyle``, a courier's days in the
///   ``ArrivalText`` style, and Stop sharing in the ``TextButtonStyle``.
/// - Used by: an app's shared places and live locations in conversations and groups, and its orders on their way.
public struct LocationCard: View {
    /// What a card shares: a place, once, or where someone is as they move.
    public enum Sharing: Sendable, Hashable {
        /// A place, shared once.
        case place
        /// Where someone is as they move, until `until`; `updated` is when it last moved, as the app last heard.
        case live(until: Date, updated: Date)
        /// A live location that has stopped, at its end or sooner.
        case ended
        /// Someone on their way to the person with something, such as a courier with an order: `arrival` is when
        /// they're expected, the earliest to the latest; nil while it isn't known, or once they've arrived. Where
        /// they are is the app's words, `status`, never a place the kit is given.
        case courier(arrival: ClosedRange<Date>?)
    }

    private let place: PlaceSummary
    private let sharing: Sharing
    private let status: Text?
    private let sharer: Avatar?
    private let onOpen: () -> Void
    private let onStop: (() -> Void)?

    /// Creates a shared location's card.
    ///
    /// - Parameters:
    ///   - place: The place, with the snapshot of its map the app made.
    ///   - sharing: Whether it's a place, a live location and until when, or a courier on the way; a place by default.
    ///   - status: The app's words for where it stands, such as a courier's "3 stops away", "Nearby" or "Arrived":
    ///     the first line under the address, before the kit's own, and read in that order; none by default.
    ///   - sharer: The face of who's sharing, such as `Avatar(name, image: photo, size: .small)`, drawn as the pin and
    ///     read by its name first in the card's value; nil, the default, for the place's symbol.
    ///   - onOpen: What a tap on the card does, such as showing the place on the app's map.
    ///   - onStop: What Stop sharing does on one's own live location; nil, the default, for no button.
    public init(
        _ place: PlaceSummary,
        sharing: Sharing = .place,
        status: Text? = nil,
        sharer: Avatar? = nil,
        onOpen: @escaping () -> Void,
        onStop: (() -> Void)? = nil
    ) {
        self.place = place
        self.sharing = sharing
        self.status = status
        self.sharer = sharer
        self.onOpen = onOpen
        self.onStop = onStop
    }

    /// The card, as it stands at each moment it updates.
    public var body: some View {
        TimelineView(LocationCardLook.schedule(sharing)) { context in
            LocationCardFace(
                place: place,
                sharing: sharing,
                status: status,
                sharer: sharer,
                now: context.date,
                onOpen: onOpen,
                onStop: onStop
            )
        }
    }
}

/// A location card at one moment: the map, the place's words, where its sharing stands, and Stop sharing.
private struct LocationCardFace: View {
    let place: PlaceSummary
    let sharing: LocationCard.Sharing
    let status: Text?
    let sharer: Avatar?
    let now: Date
    let onOpen: () -> Void
    let onStop: (() -> Void)?

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.locale) private var locale
    @EnvironmentLog private var log

    var body: some View {
        let spacing = LocationCardSpacing(theme.components.locationCard, in: theme).spacing
        let events = LocationCardEvents(log: log)
        let phase = LocationCardLook.phase(sharing, at: now)
        let lines = self.lines(spoken: false)
        let open = { LocationCardLook.open(events: events, onOpen: onOpen) }
        let spoken = self.lines(spoken: true).map(\.text)
        let details = LocationCardLook.details(sharer: sharer?.name, address: place.address, lines: spoken)
        let accessibility = LocationCardLook.accessibility(name: place.name, details: details)
        VStack(alignment: .leading, spacing: spacing) {
            Button(action: open) {
                card(lines: lines, spacing: spacing)
            }
            .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
            .viewAccessibility(accessibility) { (_: LocationCardLook.Action) in
                open()
            }
            if LocationCardLook.showsStop(phase, canStop: onStop != nil), let onStop {
                Button {
                    LocationCardLook.stop(events: events, onStop: onStop)
                } label: {
                    Text(LocationCardLook.stopWords)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TextButtonStyle(tone: .danger))
            }
        }
        .onAppear {
            events.appeared(phase)
        }
        .onChange(of: phase) { _, phase in
            events.changed(to: phase)
        }
    }

    /// The lines under the address at this moment, as they're shown, or as VoiceOver reads them where `spoken`.
    private func lines(spoken: Bool) -> [LocationCardLine] {
        let moment = LocationCardMoment(now: now, calendar: calendar, timeZone: timeZone, locale: locale)
        return LocationCardLook.lines(sharing, status: status, at: moment, spoken: spoken)
    }

    /// The map with the pin in its middle, the sharer's face or the place's symbol, then the name, the address and
    /// the `lines` saying where it stands; without a map, the pin leads the name.
    private func card(lines: [LocationCardLine], spacing: CGFloat) -> some View {
        let symbol = LocationCardLook.symbol(place)
        return VStack(alignment: .leading, spacing: spacing) {
            if let snapshot = place.snapshot {
                // Half as tall as it is wide, whatever the snapshot's own shape.
                Color.clear
                    .aspectRatio(2, contentMode: .fit)
                    .overlay {
                        LoadedImage(snapshot)
                    }
                    .overlay {
                        mapPin(symbol: symbol)
                    }
                    .clipShape(LoadedImageLook.clipShape(theme.components.loadedImage, in: theme))
            }
            HStack(alignment: .firstTextBaseline, spacing: spacing) {
                if place.snapshot == nil {
                    pin(symbol: symbol, textStyle: .headline)
                }
                words(lines: lines)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The pin leading the name where there's no map: the sharer's face where the app gave one, else the place's symbol
    /// in the accent at `textStyle`.
    @ViewBuilder
    private func pin(symbol: String, textStyle: Font.TextStyle) -> some View {
        if let sharer {
            sharer
        } else {
            Icon(systemImage: symbol, coloring: .accent, textStyle: textStyle)
        }
    }

    /// The pin over the map: the sharer's face where the app gave one, else the place's symbol on the theme's surface
    /// over media, in the colour that surface gives, so it shows over a map of any colour, the accent's too.
    @ViewBuilder
    private func mapPin(symbol: String) -> some View {
        if let sharer {
            sharer
        } else {
            Icon(systemImage: symbol, coloring: .inherited, textStyle: .title)
                .padding(theme.spacing.xSmall)
                .surface(LocationCardLook.pinSurface, in: Circle())
        }
    }

    /// The name, the address, and the `lines` saying where it stands, the first after the live symbol, each wrapping.
    private func words(lines: [LocationCardLine]) -> some View {
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            place.name
                .textRole(.headline)
                .fixedSize(horizontal: false, vertical: true)
            if let address = place.address {
                address
                    .textRole(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let first = lines.first {
                Label {
                    first.text
                } icon: {
                    Image(systemName: LocationCardLook.liveSymbol)
                }
                .labelStyle(.caption)
            }
            // Each line is known by what it says, never by its place.
            ForEach(lines.dropFirst()) { line in
                line.text
                    .textRole(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // The app's words, the name, the address and a courier's status, meet the card's edges in any script.
        .textMarkRoom()
    }
}

#Preview("Location card") {
    let place = PlaceSummary(
        id: "cafe",
        name: Text(verbatim: "Corner Café"),
        address: Text(verbatim: "12 Market Road"),
        snapshot: ImageReference(id: "map")
    )
    let nothing = {}
    ThemesPreview {
        VStack(spacing: 16) {
            LocationCard(place, onOpen: nothing)
            LocationCard(
                place,
                sharing: .live(until: .now.addingTimeInterval(3_600), updated: .now.addingTimeInterval(-120)),
                onOpen: nothing,
                onStop: nothing
            )
            LocationCard(PlaceSummary(id: "stop", name: Text(verbatim: "Bus stop")), sharing: .ended, onOpen: nothing)
        }
        .frame(width: 300)
    }
}
