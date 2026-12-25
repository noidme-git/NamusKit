import NamusKitCore
import SwiftUI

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

/// What a place picker's rows, bar and map act with: choosing a place, by its list and its position in it, or a live
/// length, or the map coming to rest under the pin, which the template writes before the app's answer runs.
///
/// The template gives the slots one as it draws them.
@MainActor
public struct PlacePickerProxy {
    private let events: PlacePickerTemplateEvents
    private let choosePlace: @MainActor (PlacePickerList, Int) -> Void
    private let chooseLength: @MainActor (Int) -> Void
    private let movedPin: (@MainActor () -> Void)?

    /// A proxy writing to `events`, choosing places with `choose` and live lengths with `chooseLiveLength`, and
    /// answering the map's rest under the pin with `pinMoved`, where the picker has a pin.
    init(
        events: PlacePickerTemplateEvents,
        choose: @escaping @MainActor (PlacePickerList, Int) -> Void,
        chooseLiveLength: @escaping @MainActor (Int) -> Void,
        pinMoved: (@MainActor () -> Void)? = nil
    ) {
        self.events = events
        choosePlace = choose
        chooseLength = chooseLiveLength
        movedPin = pinMoved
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

    /// Tells the picker its map came to rest under the pin, a new centre below it, as the app's map settles after
    /// people move it: writes it, without the place, then runs the app's `pinMoved`. Does nothing more in a picker
    /// without a pin.
    public func movePin() {
        guard let movedPin else { return }
        events.pinMoved()
        movedPin()
    }
}

/// A place picker's rules: how tall its panel is, what VoiceOver reads of its map, its recentre button's words, and
/// what recentring does. Pure value code, but for the events it's handed.
enum PlacePickerTemplateLook {
    /// The panel's height in a screen `height` points tall: all of it while people search, as a sheet's large height;
    /// else `share` of it, the theme's share for a panel, from 0 to 1, but never so much that the map has less than
    /// `mapKeeps` points, the room its recentre button needs, or 0 for none.
    static func panelHeight(in height: CGFloat, isSearching: Bool, share: CGFloat, mapKeeps: CGFloat = 0) -> CGFloat {
        isSearching ? height : min(height * share, max(height - mapKeeps, 0))
    }

    /// What VoiceOver reads of the pin: nothing, as the app's address line says where it stands.
    static let pinAccessibility = ViewAccessibility(isHidden: true)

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
/// place chosen, by its list and position, each live length, by position, each recentre, and each rest of the map
/// under the pin. Never a place, its coordinates or its distance.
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

    /// People moved the map, and it came to rest under the pin: never where.
    func pinMoved() {
        log.info("pinMoved")
    }
}
