import NamusKitCore
import SwiftUI

/// What a shared location's card says, when it's live, what VoiceOver hears of it, and what its taps do: pure value
/// code, and the seams its view goes through.
enum LocationCardLook {
    /// The one thing VoiceOver's activation does: open the place.
    enum Action: Hashable, Sendable {
        /// Open the place, as a tap on the card does.
        case open
    }

    /// Where a card's sharing stands.
    enum Phase: String, Sendable, Hashable, CaseIterable {
        /// A place, shared once.
        case place
        /// A live location, still moving with the person.
        case live
        /// A live location that has stopped.
        case ended
        /// Someone on their way with something, such as a courier with an order: it never ends by itself, and the
        /// app says when they've arrived.
        case courier
    }

    /// Where `sharing` stands at `now`: a live location ends at its end, whether or not the app has said so yet.
    static func phase(_ sharing: LocationCard.Sharing, at now: Date) -> Phase {
        switch sharing {
        case .place: .place
        case .live(let end, _): now < end ? .live : .ended
        case .ended: .ended
        case .courier: .courier
        }
    }

    /// The lines under the address at `moment`, in order: the app's `status`, where it gives one; a courier's
    /// arrival; then the kit's own, as ``status(_:at:calendar:timeZone:locale:)`` writes them. Where `spoken`, they're
    /// written as VoiceOver reads them, an arrival's days in full words.
    static func lines(
        _ sharing: LocationCard.Sharing,
        status: Text?,
        at moment: LocationCardMoment,
        spoken: Bool = false
    ) -> [LocationCardLine] {
        let app = status.map { LocationCardLine(id: .app, text: $0) }
        let arrival = arrival(sharing, at: moment, spoken: spoken).map { LocationCardLine(id: .arrival, text: $0) }
        let kit = Self.status(
            sharing,
            at: moment.now,
            calendar: moment.calendar,
            timeZone: moment.timeZone,
            locale: moment.locale
        )
        .map { LocationCardLine(id: .kit($0.key), text: Text($0)) }
        return [app, arrival].compactMap(\.self) + kit
    }

    /// When a courier is expected, as a line of its own: the hours, "2:00 – 3:00 pm", where the window starts and ends
    /// on the day of `moment`; else its days as an arrival's are written, "Tomorrow" or "Thu, 24 Dec". The kit adds
    /// no words: the system's own formats write them in the moment's locale and time zone. Nil for any other sharing,
    /// and while the app doesn't know when.
    static func arrival(_ sharing: LocationCard.Sharing, at moment: LocationCardMoment, spoken: Bool) -> Text? {
        guard case .courier(let arrival?) = sharing else { return nil }
        let (now, timeZone) = (moment.now, moment.timeZone)
        let zoned = TimestampFormat.zoned(moment.calendar, in: timeZone)
        let words: ViewAccessibility.Words
        if zoned.isDate(arrival.lowerBound, inSameDayAs: now), zoned.isDate(arrival.upperBound, inSameDayAs: now) {
            let hours = Date.IntervalFormatStyle(
                date: .omitted,
                time: .shortened,
                locale: moment.locale,
                calendar: zoned,
                timeZone: timeZone
            )
            words = .formatted(arrival.lowerBound..<arrival.upperBound, format: hours)
        } else {
            let days = ArrivalText.style(namesDays: true, now: now, calendar: moment.calendar, timeZone: timeZone)
            words = .formatted(arrival, format: spoken ? days.spoken : days)
        }
        return words.text(in: moment.locale)
    }

    /// When the card updates: each minute of a live location, so how long ago it moved stays true, and at its end;
    /// each minute until a courier's window ends, so a day's name turns to its hours as that day starts; never for a
    /// place or a location that has ended.
    static func schedule(_ sharing: LocationCard.Sharing) -> CountdownSchedule {
        switch sharing {
        case .live(let end, _): CountdownSchedule(end: end, step: .minute)
        case .courier(let arrival?): CountdownSchedule(end: arrival.upperBound, step: .minute)
        default: CountdownSchedule(end: .distantPast, step: .minute)
        }
    }

    /// What the symbol over the map stands on: the theme's surface over media, whose content colour reads on its own
    /// fill, so the pin shows over a map of any colour, the accent's too, as every mark the kit draws over a picture.
    static let pinSurface = SurfaceRole.overlayOnMedia

    /// The symbol in the middle of the map, or before the name without one: the place's own, else the kit's pin, as a
    /// place's row shows it.
    static func symbol(_ place: PlaceSummary) -> String {
        PlaceRowLook.symbol(place.systemImage, isCurrentLocation: false)
    }

    /// The symbol before where a live location stands: the location arrow, as a place's row shows the person's own.
    static let liveSymbol = PlaceRowLook.currentLocationSymbol

    /// The lines under the address: "Live until 15:30" and "Updated 2 min. ago" while it's live, "Live location
    /// ended" once it has, and none for a place. The times are written in `locale` and `timeZone`, as a timestamp is.
    static func status(
        _ sharing: LocationCard.Sharing,
        at now: Date,
        calendar: Calendar,
        timeZone: TimeZone,
        locale: Locale
    ) -> [LocalizedStringResource] {
        switch (sharing, phase(sharing, at: now)) {
        case (.live(let end, let updated), .live):
            let time = TimestampFormat.timeStyle(calendar: calendar, timeZone: timeZone).locale(locale)
            let ago = TimestampFormat.relativeStyle(for: updated, now: now, calendar: calendar).locale(locale)
            return [
                LocalizedStringResource(
                    "Live until \(end, format: time)",
                    locale: locale,
                    bundle: #bundle,
                    comment: """
                        A line on a live location shared in a conversation: until when it moves with the person. The \
                        time is already written as the language writes one, such as 15:30.
                        """
                ),
                LocalizedStringResource(
                    "location-card.updated \(now, format: ago)",
                    locale: locale,
                    bundle: #bundle,
                    comment: """
                        A line on a live location shared in a conversation: when it last moved, already written as \
                        the language says how long ago, such as 2 min. ago, or now.
                        """
                )
            ]
        case (_, .ended):
            return [
                LocalizedStringResource(
                    "Live location ended",
                    locale: locale,
                    bundle: #bundle,
                    comment: "A line on a live location shared in a conversation, once it stops moving with the person."
                )
            ]
        default:
            return []
        }
    }

    /// "Stop sharing": the button under one's own live location.
    static let stopWords = LocalizedStringResource(
        "Stop sharing",
        bundle: #bundle,
        comment: "The button under a person's own live location in a conversation: others no longer see where they are."
    )

    /// Whether Stop sharing shows: while the location is live, where the app can stop it, as for the person's own.
    static func showsStop(_ phase: Phase, canStop: Bool) -> Bool {
        canStop && phase == .live
    }

    /// What VoiceOver reads after the place's name, in order: whose location it is, where the app gives the sharer's
    /// name, the address, then the `lines` saying where it stands, as "Asha Rao, 12 Market Road, Live until 15:30".
    static func details(sharer: String?, address: Text?, lines: [Text]) -> [Text] {
        let name = sharer.flatMap { $0.isEmpty ? nil : Text(verbatim: $0) }
        return [name, address].compactMap(\.self) + lines
    }

    /// What VoiceOver hears of the card: one button by the place's name, with `details`, whose location it is, its
    /// address and where the sharing stands, as its value; a double tap opens it, and Voice Control answers to the
    /// name.
    static func accessibility(name: Text, details: [Text]) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(.given(name)),
            value: SpokenList.joined(details).map(ViewAccessibility.Words.given),
            traits: .isButton,
            activation: ViewAccessibility.ActionValue(Action.open),
            inputLabels: [.given(name)]
        )
    }

    /// What a tap on the card does: writes it, then runs the app's `onOpen`, such as showing the place on its map.
    static func open(events: LocationCardEvents, onOpen: () -> Void) {
        events.opened()
        onOpen()
    }

    /// What Stop sharing does: writes the tap, then runs the app's `onStop`.
    static func stop(events: LocationCardEvents, onStop: () -> Void) {
        events.stopTapped()
        onStop()
    }
}

/// What a shared location's card writes to the log, under "ui.location-card": where its sharing stands as it appears
/// and as that changes, each tap that opens it, and Stop sharing. Never the place's name or address, a distance, or
/// where anyone is.
struct LocationCardEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.location-card"

    /// Events written to `log`, under the card's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The card appeared in `phase`.
    func appeared(_ phase: LocationCardLook.Phase) {
        log.debug("appeared phase=\(name: phase)")
    }

    /// The card's sharing moved to `phase`, such as a live location reaching its end.
    func changed(to phase: LocationCardLook.Phase) {
        log.debug("phaseChanged phase=\(name: phase)")
    }

    /// A person opened the place.
    func opened() {
        log.info("opened")
    }

    /// A person tapped Stop sharing.
    func stopTapped() {
        log.info("stopTapped")
    }
}

/// The space between a location card's parts where it's drawn: the location card tokens over the theme's, at the
/// density there.
struct LocationCardSpacing: Hashable {
    /// The space between the map, the place's words, where the sharing stands and Stop sharing.
    let spacing: CGFloat

    /// The spacing of a card with `tokens` in `theme`.
    init(_ tokens: LocationCardTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
    }
}

/// One line under a location card's address, known by what it says rather than where it sits, so a line that comes or
/// goes leaves the others as they are.
struct LocationCardLine: Identifiable {
    /// Where a line's words come from.
    enum Source: Hashable {
        /// The app's words for where it stands.
        case app
        /// When a courier is expected.
        case arrival
        /// One of the kit's own, by its key.
        case kit(String)
    }

    /// Where its words come from.
    let id: Source
    /// Its words.
    let text: Text
}

/// The moment a location card is drawn at, and how its times are written there.
struct LocationCardMoment {
    /// The moment.
    let now: Date
    /// The calendar its days are counted in.
    let calendar: Calendar
    /// The time zone its times are shown in.
    let timeZone: TimeZone
    /// The locale its times are written in.
    let locale: Locale
}
