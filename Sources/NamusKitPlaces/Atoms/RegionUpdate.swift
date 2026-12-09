import Foundation

/// What a ``LocationSource`` reports about a region it watches: whether the device is inside it now.
public struct RegionUpdate: Sendable, Hashable {
    /// The identifier the region is watched under.
    public var identifier: String
    /// Whether the device is inside the region.
    public var state: RegionState
    /// When the system saw the device cross into this state.
    public var date: Date

    /// Creates an update.
    ///
    /// - Parameters:
    ///   - identifier: The identifier the region is watched under.
    ///   - state: Whether the device is inside the region.
    ///   - date: When the system saw the device cross into this state.
    public init(identifier: String, state: RegionState, date: Date) {
        self.identifier = identifier
        self.state = state
        self.date = date
    }
}
