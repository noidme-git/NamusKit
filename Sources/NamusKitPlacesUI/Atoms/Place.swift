import NamusKitPlaces
import NamusKitUI

/// A place a picker offers: a shop, a station, a meeting point, as the app's search found it.
///
/// The app makes these from its own search, such as MapKit's, and hands them to a ``PlacePickerModel`` through its
/// ``PlaceSearch``. The model shows each as NamusKitUI's `PlaceSummary`, with a distance rounded for the precision of
/// the person's location (``ApproximateDistance``).
///
/// Like NamusKitPlaces' values, a place isn't `CustomStringConvertible`: its name, address and coordinate never go into
/// a log by accident. The kit's logs write only its ``id``, redacted.
///
/// ```swift
/// Place(id: item.identifier, name: item.name, address: item.address, coordinate: coordinate, systemImage: "tram")
/// ```
public struct Place: Sendable, Hashable, Identifiable {
    /// The place's identifier, as the app's search gives it. Logs write it only redacted.
    public var id: String
    /// What the place is called, shown as it is.
    public var name: String
    /// Its address, as the app writes it; nil for none.
    public var address: String?
    /// Where it is.
    public var coordinate: Coordinate
    /// An SF Symbol for its kind, such as a shop or a station; nil for the views' own pin.
    public var systemImage: String?
    /// A snapshot of the map around it, made by the app; nil for none. The kit draws no live map.
    public var snapshot: ImageReference?

    /// Creates a place.
    ///
    /// - Parameters:
    ///   - id: The place's identifier.
    ///   - name: What the place is called.
    ///   - address: Its address; none by default.
    ///   - coordinate: Where it is.
    ///   - systemImage: An SF Symbol for its kind; the views' pin by default.
    ///   - snapshot: A snapshot of the map around it; none by default.
    public init(
        id: String,
        name: String,
        address: String? = nil,
        coordinate: Coordinate,
        systemImage: String? = nil,
        snapshot: ImageReference? = nil
    ) {
        self.id = id
        self.name = name
        self.address = address
        self.coordinate = coordinate
        self.systemImage = systemImage
        self.snapshot = snapshot
    }
}
