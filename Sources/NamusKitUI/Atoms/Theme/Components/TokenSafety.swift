import SwiftUI

/// The floors the kit keeps under every component's tokens, whatever the theme and the overrides say: applied once,
/// after the last override, where each component works out its values.
///
/// Lengths and durations never go below zero and shares stay from 0 to 1. The surface keeps the others where it
/// draws: an edge never drops below the theme's edge for things people act on
/// (``Theme/Borders/width(for:isInteractive:resting:)``, at least thin with Increase Contrast), and any material turns
/// solid with Reduce Transparency (``ResolvedTheme/material(for:)``). A control's label always takes taps over at least
/// ``HitArea/minimumSize`` (``ButtonChromeLook/labelAccessibility``), and motion goes through the theme's resolved
/// ``Theme/MotionStyle``.
enum TokenSafety {
    /// `length`, never below zero; zero when it isn't a number.
    static func length(_ length: CGFloat) -> CGFloat {
        length.isNaN ? 0 : max(length, 0)
    }

    /// `padding` with no side below zero.
    static func padding(_ padding: Theme.ControlPadding) -> Theme.ControlPadding {
        Theme.ControlPadding(vertical: length(padding.vertical), horizontal: length(padding.horizontal))
    }

    /// `share` kept from 0 to 1; 1 when it isn't a number.
    static func share(_ share: CGFloat) -> CGFloat {
        share.isNaN ? 1 : min(max(share, 0), 1)
    }

    /// `duration` in seconds, never below zero.
    static func seconds(_ duration: Duration) -> TimeInterval {
        let (seconds, attoseconds) = duration.components
        return max(Double(seconds) + Double(attoseconds) / 1e18, 0)
    }
}
