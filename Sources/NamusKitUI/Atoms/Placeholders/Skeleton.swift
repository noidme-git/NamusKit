import Foundation
import SwiftUI

/// A block that stands for content while it loads: a line of text, a picture, a button, an avatar.
///
/// It's drawn in the palette's fill, in its kind's shape, with the theme's small corners on a rounded rectangle.
/// Without a width it stretches across the space it's given; without a height it's one line of body text tall, and
/// grows with Dynamic Type. A circle is as tall as it's wide.
///
/// Put the blocks of one placeholder in a container marked with `skeleton(_:)`, which pulses them together and reads
/// them to VoiceOver as one "Loading" element:
///
/// ```swift
/// HStack {
///     SkeletonBlock(.circle, width: 40)
///     VStack(alignment: .leading) {
///         SkeletonBlock(.roundedRectangle, width: 160)
///         SkeletonBlock(.roundedRectangle, width: 96, height: 12)
///     }
/// }
/// .skeleton(true)
/// ```
///
/// VoiceOver skips a block of its own. It writes nothing to the log: the view that loads the content writes its
/// loads.
public struct SkeletonBlock: View {
    /// The shape of a block.
    public enum Kind: Sendable, Hashable, CaseIterable {
        /// Square corners: a picture that fills its frame.
        case rectangle
        /// The theme's small corners: a line of text, a picture, a card.
        case roundedRectangle
        /// Round ends: a button or a chip.
        case capsule
        /// A circle: an avatar or a round icon.
        case circle
    }

    private let kind: Kind
    private let width: CGFloat?
    private let height: CGFloat?

    /// Creates a block.
    ///
    /// - Parameters:
    ///   - kind: The block's shape: a rounded rectangle by default.
    ///   - width: How wide the block is, in points; nil to stretch across the space it's given, or, for a circle, to
    ///     be as wide as it's tall.
    ///   - height: How tall the block is, in points; nil for one line of body text, or, for a circle, to be as tall as
    ///     it's wide.
    public init(_ kind: Kind = .roundedRectangle, width: CGFloat? = nil, height: CGFloat? = nil) {
        self.kind = kind
        self.width = width
        self.height = height
    }

    @Environment(\.resolvedTheme) private var theme
    @ScaledMetric(relativeTo: .body) private var lineHeight: CGFloat = 16

    /// The block.
    public var body: some View {
        let size = SkeletonBlockMetrics.size(kind, width: width, height: height, lineHeight: lineHeight)
        SkeletonBlockMetrics.shape(kind, corners: theme.corners)
            .fill(theme.palette.fill)
            .frame(width: size.width, height: size.height)
            .frame(maxWidth: size.width == nil ? .infinity : nil)
            .accessibilityHidden(true)
    }
}

/// A block's size and shape.
enum SkeletonBlockMetrics {
    /// The size of a block of `kind`: the width and height asked for, with one `lineHeight` for a missing height
    /// and no width (stretching) for a missing width, except a circle, which takes its missing side from the other.
    static func size(
        _ kind: SkeletonBlock.Kind,
        width: CGFloat?,
        height: CGFloat?,
        lineHeight: CGFloat
    ) -> (width: CGFloat?, height: CGFloat) {
        guard kind == .circle else { return (width, height ?? lineHeight) }
        let side = width ?? height ?? lineHeight
        return (width ?? side, height ?? side)
    }

    /// The shape of a block of `kind`, with the theme's small radius on a rounded rectangle.
    static func shape(_ kind: SkeletonBlock.Kind, corners: Theme.Corners) -> SurfaceShape {
        switch kind {
        case .rectangle: .rectangle
        case .roundedRectangle: .roundedRectangle(radius: corners.small)
        case .capsule: .capsule
        case .circle: .circle
        }
    }
}

extension View {
    /// Shows this view as a placeholder while `isLoading`: its text and images drawn as blocks, as SwiftUI's
    /// `redacted(reason: .placeholder)` draws them, along with any ``SkeletonBlock`` in it, all pulsing gently
    /// together in the theme's motion.
    ///
    /// While loading, the view takes no taps, and VoiceOver reads it as one element, "Loading", rather than the
    /// placeholder's parts. It doesn't pulse where motion is reduced, by Reduce Motion or by the theme. When
    /// `isLoading` turns `false`, the view shows as it is, keeping its identity and state.
    ///
    /// ```swift
    /// ProductRow(product)
    ///     .skeleton(product.isPlaceholder)
    /// ```
    ///
    /// It writes nothing to the log: the view that loads the content writes its loads.
    public func skeleton(_ isLoading: Bool) -> some View {
        modifier(SkeletonModifier(isLoading: isLoading))
    }
}

/// A view shown as a placeholder: redacted, pulsing, out of reach of taps, and one "Loading" element to VoiceOver.
private struct SkeletonModifier: ViewModifier {
    let isLoading: Bool

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        let period = SkeletonPulse.period(for: theme.motion)
        let pulses = isLoading && period != nil
        TimelineView(.animation(paused: !pulses)) { context in
            content
                .redacted(reason: isLoading ? .placeholder : [])
                .opacity(pulses ? SkeletonPulse.opacity(at: context.date, period: period ?? 1) : 1)
        }
        .allowsHitTesting(!isLoading)
        .accessibilityHidden(isLoading)
        .overlay {
            if isLoading {
                Color.clear
                    .accessibilityElement()
                    .accessibilityLabel(
                        Text(
                            "Loading",
                            bundle: #bundle,
                            comment: "VoiceOver's reading of content shown as placeholders while it loads."
                        )
                    )
            }
        }
    }
}

/// How a placeholder pulses: its opacity rises and falls smoothly, at a pace the theme's motion sets.
enum SkeletonPulse {
    /// The lowest opacity in a pulse.
    static let minimumOpacity = 0.45

    /// The time of one pulse, in seconds, in `motion`: slower where motion is calm, quicker where it's lively; nil
    /// where motion is reduced, which doesn't pulse.
    static func period(for motion: Theme.MotionStyle) -> TimeInterval? {
        switch motion {
        case .reduced: nil
        case .calm: 2
        case .standard: 1.6
        case .expressive: 1.2
        }
    }

    /// The opacity at `date` in pulses of `period` seconds: fully opaque at the start of each pulse, at
    /// ``minimumOpacity`` halfway through, and smooth between. Every placeholder shares the clock, so all pulse
    /// together.
    static func opacity(at date: Date, period: TimeInterval) -> Double {
        guard period > 0 else { return 1 }
        let phase = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
        let depth = (1 - cos(2 * .pi * phase)) / 2
        return 1 - (1 - minimumOpacity) * depth
    }
}

#Preview("Skeleton") {
    ThemesPreview {
        SkeletonBlock(.circle, width: 40)
        VStack(alignment: .leading) {
            SkeletonBlock(width: 120)
            SkeletonBlock(.capsule, width: 72, height: 24)
        }
        .skeleton(true)
        Text(verbatim: "Loading text")
            .skeleton(true)
    }
}
