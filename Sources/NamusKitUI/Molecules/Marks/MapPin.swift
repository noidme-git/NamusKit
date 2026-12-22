import SwiftUI

/// The kit's pin over a map: a place's symbol on the theme's surface over media, in a disc, in the colour that surface
/// gives, so it shows over a map of any colour, the accent's too, as every mark the kit draws over a picture. The
/// disc's middle marks the place.
///
/// The one owner of how a pin looks over the app's map, whether the map is a snapshot in a card or live under a
/// picker. It draws nothing VoiceOver reads by itself and writes nothing to the log: what it stands over says where.
///
/// - Made of: an ``Icon`` at the title size on the ``SurfaceRole/overlayOnMedia`` surface, in a circle.
/// - Used by: ``LocationCard``, ``PlacePickerTemplate``.
struct MapPin: View {
    /// The place's symbol, such as the kit's pin.
    let symbol: String

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Icon(systemImage: symbol, coloring: .inherited, textStyle: .title)
            .padding(theme.spacing.xSmall)
            .surface(MapPinLook.surface, in: Circle())
    }
}

/// What a map pin stands on. Pure value code: it writes nothing to the log.
enum MapPinLook {
    /// The theme's surface over media, whose content colour reads on its own fill, so the pin shows over a map of any
    /// colour.
    static let surface = SurfaceRole.overlayOnMedia
}
