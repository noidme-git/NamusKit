import NamusKitPlaces
import SwiftUI

/// A channel for people nearby: a geohash cell, either the one the person is in or one of the eight around it.
///
/// A ``NearbyChannelsModel`` gives the person's own cell and its neighbours, all of the length that covers the radius
/// the app asked for. Subscribe to all of them, to hear everyone within the radius, and post to the person's own:
/// nobody learns more than which cell they're in. Name each channel by its ``geohash`` in the app's own way.
///
/// A channel is a place, as precise as its cell, so it isn't `CustomStringConvertible`, and the kit's logs never write
/// it.
public struct NearbyChannel: Sendable, Hashable, Identifiable {
    /// The channel's cell.
    public let geohash: Geohash
    /// Where the cell is from the person's own: nil for their own.
    public let direction: Geohash.Direction?

    /// Creates a channel.
    ///
    /// - Parameters:
    ///   - geohash: The channel's cell.
    ///   - direction: Where it is from the person's own cell; nil for their own.
    public init(geohash: Geohash, direction: Geohash.Direction?) {
        self.geohash = geohash
        self.direction = direction
    }

    /// The channel's identifier: its cell.
    public var id: Geohash {
        geohash
    }

    /// Whether it's the cell the person is in: the one to post to.
    public var isCurrent: Bool {
        direction == nil
    }

    /// What a channel list says about it: "Here" for the person's own cell, else its direction, such as "North-east".
    public var title: Text {
        Words.channel(direction)
    }
}

extension LocationPrecision {
    /// What a precision picker says for it: "Exact", "Neighbourhood" or "District".
    public var title: Text {
        Words.precisionTitle(self)
    }

    /// What it means, under its title: "Your exact location", or "Within about 1 km" with the size of a coarse
    /// precision's cell, in the person's units.
    public var detail: Text {
        Words.precisionDetail(self)
    }
}
