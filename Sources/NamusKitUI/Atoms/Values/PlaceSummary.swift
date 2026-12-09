import SwiftUI

/// A place in a list or on a card: a shop to pick up from, a meeting point, a shared location.
///
/// It holds no coordinates: the kit draws no live map, and shows a snapshot the app made instead. The distance is as
/// the app gives it, which it may make coarse first; the kit's views show it in whole units of the person's locale.
///
/// ```swift
/// PlaceSummary(
///     id: store.id,
///     name: Text(verbatim: store.name),
///     address: Text(verbatim: store.address),
///     distance: Measurement(value: 2.4, unit: .kilometers),
///     systemImage: "bag"
/// )
/// ```
public struct PlaceSummary: Sendable, Equatable, Identifiable {
    /// The place's identifier. The kit's logs write it only redacted.
    public var id: String
    /// What the place is called.
    public var name: Text
    /// Its address, as the app writes it; nil for none.
    public var address: Text?
    /// How far it is from the person; nil to show no distance.
    public var distance: Measurement<UnitLength>?
    /// An SF Symbol for its kind, such as a shop or a station; nil for the kit's own pin.
    public var systemImage: String?
    /// A snapshot of the map around it, made by the app; nil for none.
    public var snapshot: ImageReference?

    /// Creates a place's summary.
    ///
    /// - Parameters:
    ///   - id: The place's identifier.
    ///   - name: What the place is called.
    ///   - address: Its address; none by default.
    ///   - distance: How far it is; none by default.
    ///   - systemImage: An SF Symbol for its kind; the kit's pin by default.
    ///   - snapshot: A snapshot of the map around it; none by default.
    public init(
        id: String,
        name: Text,
        address: Text? = nil,
        distance: Measurement<UnitLength>? = nil,
        systemImage: String? = nil,
        snapshot: ImageReference? = nil
    ) {
        self.id = id
        self.name = name
        self.address = address
        self.distance = distance
        self.systemImage = systemImage
        self.snapshot = snapshot
    }
}
