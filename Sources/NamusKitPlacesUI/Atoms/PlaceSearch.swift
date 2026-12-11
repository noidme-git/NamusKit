import NamusKitPlaces

/// Finds places for a picker: the app's own search, such as MapKit's local search or its own directory.
///
/// A ``PlacePickerModel`` asks it for places near the person as the picker appears, with an empty query, and again,
/// after a short pause, each time the person types. The location it passes is the person's, already coarsened to the
/// picker's precision, so a search service never learns more than the picker shows; nil while it isn't known.
///
/// ```swift
/// struct MapSearch: PlaceSearch {
///     func places(matching query: String, near location: Location?) async throws -> [Place] {
///         let request = MKLocalSearch.Request()
///         request.naturalLanguageQuery = query.isEmpty ? "Points of interest" : query
///         …
///     }
/// }
/// ```
///
/// Let a search end early when its task is cancelled: the model cancels one the person has typed past.
public protocol PlaceSearch: Sendable {
    /// The places that match `query` near `location`, in the order to show them; places nearby for an empty query.
    ///
    /// - Parameters:
    ///   - query: What the person typed, trimmed; empty for places nearby.
    ///   - location: Where the person is, coarsened to the picker's precision; nil while it isn't known.
    /// - Throws: When the search couldn't be made. The picker shows ``PlacesUIError/searchFailed``.
    func places(matching query: String, near location: Location?) async throws -> [Place]
}
