import SwiftUI

/// A block that stands for content while it loads: a line of text, a picture, a button, an avatar.
///
/// It's drawn in the palette's fill, in its kind's shape, with the theme's small corners on a rounded rectangle.
/// Without a width it stretches across the space it's given; without a height it's as tall as body text's type size,
/// about the height of its letters rather than of a whole line, and grows with Dynamic Type. A circle is as tall as
/// it's wide.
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
///
/// Don't show blocks without `skeleton(_:)` around them: alone, they tell VoiceOver nothing is loading.
///
/// - Made of: a shape in the palette's fill and the theme's corners.
/// - Used by: ``GeneratedAnswerCard``'s lines while it waits,
///   ``LoadedImage`` while it loads with no preview, the placeholders of ``ConversationTemplate``,
///   ``DetailTemplate``, ``DiscoveryTemplate``, ``FormTemplate``, ``GridTemplate``, ``InfoTemplate``, ``ListTemplate``,
///   ``Shelf``, ``RailSplit``,
///   ``SearchTemplate`` and ``SettingsTemplate``, and `skeleton(_:)` containers, in an app's loading rows and cards.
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
    ///   - height: How tall the block is, in points; nil for the size of body text's type, or, for a circle, to be as
    ///     tall as it's wide.
    public init(_ kind: Kind = .roundedRectangle, width: CGFloat? = nil, height: CGFloat? = nil) {
        self.kind = kind
        self.width = width
        self.height = height
    }

    @Environment(\.resolvedTheme) private var theme
    @TextScale(relativeTo: .body) private var textScale

    /// The block.
    public var body: some View {
        let size = SkeletonBlockMetrics.size(
            kind,
            width: width,
            height: height,
            textHeight: SkeletonBlockMetrics.textHeight(textScale: textScale)
        )
        SkeletonBlockMetrics.shape(kind, corners: theme.corners)
            .fill(theme.palette.fill)
            .frame(width: size.width, height: size.height)
            .frame(maxWidth: size.width == nil ? .infinity : nil)
            .viewAccessibility(SkeletonAccessibility.block)
    }
}

/// What VoiceOver hears of placeholders: a block of its own is skipped, and a view shown as placeholders is one
/// "Loading" element in place of its parts.
struct SkeletonAccessibility: Equatable {
    /// A ``SkeletonBlock`` of its own: skipped, since it stands for nothing yet.
    static let block = ViewAccessibility.hidden

    /// The view's own parts: skipped while they're placeholders, and read as they are once loaded.
    let content: ViewAccessibility
    /// The one "Loading" element read in the view's place while it loads; nil once it's loaded.
    let loading: ViewAccessibility?

    /// What VoiceOver hears of a view that's loading, or not.
    init(isLoading: Bool) {
        content = ViewAccessibility(isHidden: isLoading)
        loading = isLoading ? .reading(Self.label) : nil
    }

    /// "Loading": what VoiceOver reads for a view shown as placeholders.
    static var label: ViewAccessibility.Words {
        .kit(loadingWords)
    }

    /// "Loading", the words of ``label``: also what a control adds to the label of an image of its own that loads.
    static var loadingWords: LocalizedStringResource {
        LocalizedStringResource(
            "Loading",
            bundle: #bundle,
            comment: "VoiceOver's reading of content shown as placeholders while it loads."
        )
    }
}

/// A block's size and shape.
enum SkeletonBlockMetrics {
    /// The height of a block that stands for text: the size of body text's type, scaled by Dynamic Type's
    /// `textScale` (1 at the default text size).
    static func textHeight(textScale: CGFloat) -> CGFloat {
        Typography.pointSize(of: .body) * textScale
    }

    /// The size of a block of `kind`: the width and height asked for, with `textHeight` for a missing height and no
    /// width (stretching) for a missing width, except a circle, which takes its missing side from the other.
    static func size(
        _ kind: SkeletonBlock.Kind,
        width: CGFloat?,
        height: CGFloat?,
        textHeight: CGFloat
    ) -> (width: CGFloat?, height: CGFloat) {
        guard kind == .circle else { return (width, height ?? textHeight) }
        let side = width ?? height ?? textHeight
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
