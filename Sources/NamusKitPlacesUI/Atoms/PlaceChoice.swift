import NamusKitPlaces

/// What the person picked in a place picker: where they are, or one of the places offered.
public enum PlaceChoice: Sendable, Hashable {
    /// Where the person is, coarsened to the picker's precision.
    case currentLocation(Location)
    /// A place the app's search offered.
    case place(Place)
}
