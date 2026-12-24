import Foundation
import NamusKitPlaces
import SwiftUI

/// The kit's own words, from its String Catalog.
enum Words {
    // MARK: Sharing

    static var starting: Text {
        Text(
            "Starting live location…",
            bundle: #bundle,
            comment: "A live location share waiting for its first location."
        )
    }

    static var sharing: Text {
        Text("Sharing live location", bundle: #bundle, comment: "A live location share that's on.")
    }

    /// "45 min left", for a share's time left that doesn't tick.
    static func timeLeft(_ left: Duration) -> Text {
        Text(
            "\(left, format: .units(allowed: [.hours, .minutes], width: .abbreviated)) left",
            bundle: #bundle,
            comment: """
                How long a live location share has left, rounded up to a minute. The argument is the time: 45 min.
                """
        )
    }

    /// Why a share ended, as a sharing screen says it.
    static func ended(_ reason: LiveShare.EndReason) -> Text {
        switch reason {
        case .expired:
            Text("Live location ended", bundle: #bundle, comment: "A live location share whose time ran out.")
        case .stopped:
            Text("You stopped sharing", bundle: #bundle, comment: "A live location share the person stopped.")
        case .authorizationRevoked:
            Text(
                "Stopped: location access is off",
                bundle: #bundle,
                comment: "A live location share that ended because the person turned location access off."
            )
        case .locationUnavailable:
            Text(
                "Stopped: your location isn't available",
                bundle: #bundle,
                comment: "A live location share that ended because the device stopped giving locations."
            )
        case .lowPowerMode:
            Text(
                "Stopped to save battery",
                bundle: #bundle,
                comment: "A live location share the app stopped as Low Power Mode came on."
            )
        case .failed:
            Text(
                "Sharing stopped: it couldn't carry on",
                bundle: #bundle,
                comment: "A live location share that ended because it couldn't go on, after more time or a restart."
            )
        }
    }

    /// "15 minutes", "1 hour", "8 hours": a duration the share sheet offers, in Foundation's words for the locale.
    static func duration(_ duration: Duration) -> Text {
        Text(duration, format: .units(allowed: [.hours, .minutes], width: .wide))
    }

    // MARK: Precision

    static func precisionTitle(_ precision: LocationPrecision) -> Text {
        switch precision {
        case .exact:
            Text("Exact", bundle: #bundle, comment: "A location precision: the device's own measure.")
        case .neighborhood:
            Text("Neighbourhood", bundle: #bundle, comment: "A location precision: to a neighbourhood, about 1 km.")
        case .district:
            Text("District", bundle: #bundle, comment: "A location precision: to a district of a town, about 5 km.")
        }
    }

    static func precisionDetail(_ precision: LocationPrecision) -> Text {
        guard precision != .exact else {
            return Text(
                "Your exact location",
                bundle: #bundle,
                comment: "Under the Exact precision: the location goes as the device measured it."
            )
        }
        let size = precision.smallestShownDistance.measurement
        return Text(
            "Within about \(size, format: .measurement(width: .abbreviated, usage: .road))",
            bundle: #bundle,
            comment: """
                Under a coarse precision: how wide the area it narrows the person down to is. The argument is 1 km.
                """
        )
    }

    // MARK: Channels

    static func channel(_ direction: Geohash.Direction?) -> Text {
        switch direction {
        case nil:
            Text("Here", bundle: #bundle, comment: "The nearby channel for the area the person is in.")
        case .north:
            Text("North", bundle: #bundle, comment: "The nearby channel for the area north of the person's.")
        case .northEast:
            Text("North-east", bundle: #bundle, comment: "The nearby channel for the area north-east of the person's.")
        case .east:
            Text("East", bundle: #bundle, comment: "The nearby channel for the area east of the person's.")
        case .southEast:
            Text("South-east", bundle: #bundle, comment: "The nearby channel for the area south-east of the person's.")
        case .south:
            Text("South", bundle: #bundle, comment: "The nearby channel for the area south of the person's.")
        case .southWest:
            Text("South-west", bundle: #bundle, comment: "The nearby channel for the area south-west of the person's.")
        case .west:
            Text("West", bundle: #bundle, comment: "The nearby channel for the area west of the person's.")
        case .northWest:
            Text("North-west", bundle: #bundle, comment: "The nearby channel for the area north-west of the person's.")
        }
    }
}
