import SwiftUI

/// A corner of the area a small view floats in, usually the screen: where your own camera rests during a call, or a
/// call that's been made small.
///
/// Corners are leading and trailing, so they mirror in right-to-left languages, as SwiftUI's alignments do. Keep one
/// in the app's state, and let people move the view with `snapsToCorners(allowed:corner:)`.
///
/// ```swift
/// @State private var corner = ScreenCorner.bottomTrailing
/// ```
public enum ScreenCorner: Sendable, Hashable, CaseIterable {
    /// The top corner on the leading side: the top left in left-to-right languages.
    case topLeading
    /// The top corner on the trailing side: the top right in left-to-right languages.
    case topTrailing
    /// The bottom corner on the leading side.
    case bottomLeading
    /// The bottom corner on the trailing side.
    case bottomTrailing

    /// A set of corners, such as those a floating view may rest in.
    public struct Set: OptionSet, Sendable, Hashable {
        /// The corners' bits.
        public let rawValue: Int8

        /// Creates a set from its bits.
        public init(rawValue: Int8) {
            self.rawValue = rawValue
        }

        /// The set holding `corner` alone.
        public init(_ corner: ScreenCorner) {
            switch corner {
            case .topLeading: self = .topLeading
            case .topTrailing: self = .topTrailing
            case .bottomLeading: self = .bottomLeading
            case .bottomTrailing: self = .bottomTrailing
            }
        }

        /// The top leading corner.
        public static let topLeading = Set(rawValue: 1 << 0)
        /// The top trailing corner.
        public static let topTrailing = Set(rawValue: 1 << 1)
        /// The bottom leading corner.
        public static let bottomLeading = Set(rawValue: 1 << 2)
        /// The bottom trailing corner.
        public static let bottomTrailing = Set(rawValue: 1 << 3)
        /// Both top corners, such as for a view that must stay clear of controls at the bottom.
        public static let top: Set = [.topLeading, .topTrailing]
        /// Both bottom corners.
        public static let bottom: Set = [.bottomLeading, .bottomTrailing]
        /// Both corners on the leading side.
        public static let leading: Set = [.topLeading, .bottomLeading]
        /// Both corners on the trailing side.
        public static let trailing: Set = [.topTrailing, .bottomTrailing]
        /// Every corner.
        public static let all: Set = [.top, .bottom]

        /// The corners in the set, in the order ``ScreenCorner/allCases`` lists them.
        var corners: [ScreenCorner] {
            ScreenCorner.allCases.filter { contains(Set($0)) }
        }
    }

    /// Whether it's one of the top corners.
    var isTop: Bool {
        self == .topLeading || self == .topTrailing
    }

    /// Whether it's on the leading side.
    var isLeading: Bool {
        self == .topLeading || self == .bottomLeading
    }

    /// The corner at the top or the bottom, on the leading side or the trailing one.
    init(isTop: Bool, isLeading: Bool) {
        switch (isTop, isLeading) {
        case (true, true): self = .topLeading
        case (true, false): self = .topTrailing
        case (false, true): self = .bottomLeading
        case (false, false): self = .bottomTrailing
        }
    }

    /// Where a view resting in it sits in the room it may move in, as a share of the room from the leading and the top
    /// edges: the unit point of the same name.
    var spot: UnitPoint {
        switch self {
        case .topLeading: .topLeading
        case .topTrailing: .topTrailing
        case .bottomLeading: .bottomLeading
        case .bottomTrailing: .bottomTrailing
        }
    }

    /// Whether it's on the left of the screen in `layoutDirection`.
    func isOnLeft(in layoutDirection: LayoutDirection) -> Bool {
        isLeading == (layoutDirection == .leftToRight)
    }
}
