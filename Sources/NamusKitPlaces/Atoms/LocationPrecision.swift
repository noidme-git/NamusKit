/// How precisely a location is kept, shared or shown: exactly, to a neighbourhood, or to a district.
///
/// Each coarse precision is named for the size of the area it narrows a person down to. The kit's services default to
/// ``district``, the coarsest, so an app asks for more only where a feature needs it: a friend finder may need
/// ``neighborhood``, and a live location on a walk home ``exact``. A coarse location is snapped to the centre of a
/// geohash cell, so every location in the cell looks the same, and the person's position inside it can't be worked
/// out from several of them (``Location/coarsened(to:)``).
///
/// It isn't the system's reduced accuracy, which the person chooses by turning Precise Location off
/// (``LocationAuthorization/Accuracy/reduced``): that one is coarser than any of these.
public enum LocationPrecision: String, Sendable, Hashable, CaseIterable, Codable {
    /// As precise as the device measured it.
    case exact
    /// To a neighbourhood: the centre of a geohash cell of 6 characters, about 1.2 by 0.6 km at the equator and
    /// narrower towards the poles.
    case neighborhood
    /// To a district of a town: the centre of a geohash cell of 5 characters, about 4.9 by 4.9 km at the equator and
    /// narrower towards the poles.
    case district

    /// The length of the geohash cell a location is snapped to at this precision; nil for ``exact``, which isn't
    /// snapped.
    public var geohashLength: Int? {
        switch self {
        case .exact: nil
        case .neighborhood: 6
        case .district: 5
        }
    }

    /// How rough a location may be and still serve at this precision: a rougher one can land in the wrong cell, or,
    /// when exact, be too far off to be worth sharing.
    var sufficientAccuracy: Distance {
        switch self {
        case .exact: .meters(100)
        case .neighborhood: .kilometers(1)
        case .district: .kilometers(5)
        }
    }
}
