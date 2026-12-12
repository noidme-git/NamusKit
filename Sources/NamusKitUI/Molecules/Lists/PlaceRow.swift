import NamusKitCore
import SwiftUI

/// A place in a picker or in results: a shop to pick up from, a meeting point, a station, or the person's own location,
/// with how far it is and its address; a tap chooses it.
///
/// ```swift
/// ForEach(Array(stores.enumerated()), id: \.element.id) { index, store in
///     PlaceRow(
///         Text(store.name),
///         address: Text(store.address),
///         distance: store.distance,
///         systemImage: "bag.fill",
///         index: index,
///         isChosen: store.id == pickup?.id
///     ) {
///         pickup = store
///     }
/// }
/// ```
///
/// It takes a place's parts, not a whole ``PlaceSummary``: an organism that lists places from summaries hands each
/// row the parts it shows.
///
/// The place's symbol, or the kit's pin, is filled in the tokens' tone and shape, and grows with the text; the name is
/// in the body role, and under it the distance, in whole units of the person's locale and never closer than its floor,
/// then the address, in the secondary role. The person's own location shows a location arrow in place of the place's
/// symbol. A chosen place shows a checkmark at the trailing edge as well as VoiceOver's "Selected", so being chosen
/// never shows by colour alone. The words wrap rather than being cut short, and at the accessibility text sizes the
/// symbol goes above them. The row keeps a little room at each edge, as ``TextMarkRoom`` does, so the vowel signs
/// Devanagari, Tamil and Telugu draw past a line's box stay inside it, at its leading edge too once the words start
/// there.
///
/// - States: with or without a distance and an address; the person's own location; chosen.
/// - Interactions: a tap runs `onChoose`.
///
/// VoiceOver reads the row as one button: the name, how far, such as "200 metres away", then the address, and
/// "Selected" once it's chosen. Voice Control answers to the name alone. The row shows the theme's focus ring and takes
/// taps over at least ``HitArea/minimumSize``. It writes to the log under "ui.place-row", at info, each tap, by the
/// row's index: never the name, the address, the distance or the place's identifier.
///
/// Don't use it to show where something is on a map: that's the app's map, which the kit doesn't draw. Don't pass an
/// exact distance the app may not show: the row rounds it down, which hides the figure, not the fact.
///
/// - Made of: an ``IconTile`` in the tokens' tone, the name and a line of a ``DistanceText`` and the address in
///   text roles, and an ``Icon`` checkmark once chosen, inside a ``TextMarkRoom``, from ``PlaceRowTokens``.
/// - Used by: an app's place and pickup-point pickers, and its search results.
public struct PlaceRow: View {
    private let place: PlaceRowContent.Place
    private let index: Int
    private let isCurrentLocation: Bool
    private let isChosen: Bool
    private let onChoose: () -> Void

    /// Creates a place row named by a localized string from the app's main bundle.
    public init(
        _ nameKey: LocalizedStringKey,
        address: Text? = nil,
        distance: Measurement<UnitLength>? = nil,
        systemImage: String? = nil,
        index: Int,
        isCurrentLocation: Bool = false,
        isChosen: Bool = false,
        onChoose: @escaping () -> Void
    ) {
        self.init(
            Text(nameKey),
            address: address,
            distance: distance,
            systemImage: systemImage,
            index: index,
            isCurrentLocation: isCurrentLocation,
            isChosen: isChosen,
            onChoose: onChoose
        )
    }

    /// Creates a place row named by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ nameResource: LocalizedStringResource,
        address: Text? = nil,
        distance: Measurement<UnitLength>? = nil,
        systemImage: String? = nil,
        index: Int,
        isCurrentLocation: Bool = false,
        isChosen: Bool = false,
        onChoose: @escaping () -> Void
    ) {
        self.init(
            Text(nameResource),
            address: address,
            distance: distance,
            systemImage: systemImage,
            index: index,
            isCurrentLocation: isCurrentLocation,
            isChosen: isChosen,
            onChoose: onChoose
        )
    }

    /// Creates a place row named by a string shown as it is, such as a shop's name.
    @_disfavoredOverload
    public init<Name: StringProtocol>(
        _ name: Name,
        address: Text? = nil,
        distance: Measurement<UnitLength>? = nil,
        systemImage: String? = nil,
        index: Int,
        isCurrentLocation: Bool = false,
        isChosen: Bool = false,
        onChoose: @escaping () -> Void
    ) {
        self.init(
            Text(name),
            address: address,
            distance: distance,
            systemImage: systemImage,
            index: index,
            isCurrentLocation: isCurrentLocation,
            isChosen: isChosen,
            onChoose: onChoose
        )
    }

    /// Creates a place row named by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - name: What the place is called.
    ///   - address: Its address, as the app writes it; none by default.
    ///   - distance: How far it is from the person, which the row rounds down; none by default.
    ///   - systemImage: An SF Symbol for its kind, such as a shop or a station; the kit's pin by default.
    ///   - index: Where the row sits in its list, from 0: what the log writes, in place of the place.
    ///   - isCurrentLocation: Whether the row is the person's own location, which shows a location arrow; false by
    ///     default.
    ///   - isChosen: Whether the place is the one chosen; false by default.
    ///   - onChoose: What a tap does: choose the place.
    public init(
        _ name: Text,
        address: Text? = nil,
        distance: Measurement<UnitLength>? = nil,
        systemImage: String? = nil,
        index: Int,
        isCurrentLocation: Bool = false,
        isChosen: Bool = false,
        onChoose: @escaping () -> Void
    ) {
        self.place = PlaceRowContent.Place(name: name, address: address, distance: distance, systemImage: systemImage)
        self.index = index
        self.isCurrentLocation = isCurrentLocation
        self.isChosen = isChosen
        self.onChoose = onChoose
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The row.
    public var body: some View {
        Button {
            PlaceRowLook.choose(index: index, events: PlaceRowEvents(log: log), onChoose: onChoose)
        } label: {
            PlaceRowContent(place: place, isCurrentLocation: isCurrentLocation, isChosen: isChosen)
        }
        .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
        .viewAccessibility(PlaceRowLook.accessibility(name: place.name, isChosen: isChosen))
    }
}

/// The row's symbol, name, distance and address, and its checkmark once chosen.
private struct PlaceRowContent: View {
    /// The parts of a place the row shows.
    struct Place {
        let name: Text
        let address: Text?
        let distance: Measurement<UnitLength>?
        let systemImage: String?
    }

    let place: Place
    let isCurrentLocation: Bool
    let isChosen: Bool

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let tokens = theme.components.placeRow
        let spacing = tokens.spacing(in: theme)
        let layout = theme.sideBySideLayout(spacing: spacing, stackedSpacing: theme.spacing.xSmall)
        HStack(spacing: spacing) {
            layout {
                IconTile(
                    Icon(
                        systemImage: PlaceRowLook.symbol(place.systemImage, isCurrentLocation: isCurrentLocation),
                        textStyle: .body
                    ),
                    fill: tokens.resolvedIconTone,
                    in: tokens.resolvedIconShape
                )
                .viewAccessibility(.hidden)
                VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                    place.name
                        .textRole(.body)
                        .fixedSize(horizontal: false, vertical: true)
                    if place.distance != nil || place.address != nil {
                        details
                            .textRole(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if isChosen {
                Icon(systemImage: PlaceRowLook.chosenSymbol, coloring: .accent, textStyle: .body)
                    .viewAccessibility(.hidden)
            }
        }
        .textMarkRoom()
        .frame(minHeight: theme.density.minimumRowHeight)
        .contentShape(.rect)
    }

    /// How far the place is, then its address: side by side, or one under the other at the accessibility sizes.
    private var details: some View {
        let layout = theme.sideBySideLayout(
            alignment: .firstTextBaseline,
            spacing: theme.spacing.xSmall,
            stackedSpacing: theme.spacing.xxSmall
        )
        return layout {
            DistanceText(place.distance)
            if let address = place.address {
                address
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// What a place row shows, what VoiceOver hears of it, and what a tap does: pure value code, which writes only what its
/// caller passes it.
enum PlaceRowLook {
    /// The symbol a place shows when the app gives none: a pin.
    static let pinSymbol = "mappin"
    /// The symbol the person's own location shows: a location arrow.
    static let currentLocationSymbol = "location.fill"
    /// The symbol a chosen place shows at the trailing edge.
    static let chosenSymbol = "checkmark"

    /// The symbol the row fills: the location arrow for the person's own location, else the place's own,
    /// `systemImage`, or the pin.
    static func symbol(_ systemImage: String?, isCurrentLocation: Bool) -> String {
        isCurrentLocation ? currentLocationSymbol : systemImage ?? pinSymbol
    }

    /// What VoiceOver hears of the row's button: its words, read as the button's label as a button reads its label,
    /// the name first; "Selected" once it's chosen; and the name alone for Voice Control.
    static func accessibility(name: Text, isChosen: Bool) -> ViewAccessibility {
        ViewAccessibility(traits: isChosen ? .isSelected : [], inputLabels: [.given(name)])
    }

    /// What a tap does: writes it, by the row's index, then runs `onChoose`.
    static func choose(index: Int, events: PlaceRowEvents, onChoose: () -> Void) {
        events.chosen(index: index)
        onChoose()
    }
}

/// What a place row writes to the log, under "ui.place-row": each tap, by the row's index. Never the name, the
/// address, the distance or the place's identifier.
struct PlaceRowEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.place-row"

    /// Events written to `log`, under the place row's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person chose the place in the row at `index`.
    func chosen(index: Int) {
        log.info("chosen index=\(index)")
    }
}

#Preview("Place row") {
    ThemesPreview {
        VStack(spacing: 0) {
            PlaceRow(
                Text(verbatim: "Corner Café"),
                address: Text(verbatim: "12 Market Road"),
                distance: Measurement(value: 2.4, unit: .kilometers),
                systemImage: "cup.and.saucer.fill",
                index: 0,
                isChosen: true
            ) {}
            PlaceRow(Text(verbatim: "Current location"), index: 1, isCurrentLocation: true) {}
        }
        .frame(width: 340)
    }
}
