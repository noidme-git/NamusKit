import NamusKitUI

extension Presence {
    /// The kind of presence, for the log: never a date.
    var kindName: String {
        switch self {
        case .hidden: "hidden"
        case .online: "online"
        case .recentlyActive: "recently active"
        case .lastSeen: "last seen"
        case .composing: "composing"
        }
    }
}
