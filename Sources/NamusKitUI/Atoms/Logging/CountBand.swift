import Foundation

/// A count as the log writes it: a band, never the exact count, so how many matches a search found or how many cards
/// a row shows is never written as it is. Pure value code: it writes nothing to the log.
enum CountBand: String, Hashable, Sendable, CaseIterable, CustomStringConvertible {
    /// None.
    case none
    /// One.
    case one
    /// From 2 to 9.
    case few
    /// 10 or more.
    case many

    /// The band `count` falls in; a count under one is none.
    init(_ count: Int) {
        switch count {
        case ...0: self = .none
        case 1: self = .one
        case 2...9: self = .few
        default: self = .many
        }
    }

    /// The band in a word, as the log writes it.
    var description: String {
        rawValue
    }
}
