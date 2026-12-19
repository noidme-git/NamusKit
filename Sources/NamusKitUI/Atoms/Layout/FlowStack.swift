import SwiftUI

/// Lays its views out in a row, as `HStack` does, and wraps them onto the next line where the row runs out of room:
/// chips, tags, swatches and filters.
///
/// The space between views, and between lines, is a step of the theme's spacing, which follows its density. Each line
/// is aligned to the leading edge, the centre or the trailing edge, and the views in a line are centred on each other.
/// A view wider than the whole row takes a line of its own, at the row's width, so its text wraps. With no width to
/// fit into, the views stay on one line.
///
/// ```swift
/// FlowStack(spacing: \.small) {
///     ForEach(interests, id: \.self) { interest in
///         Chip(interest)
///     }
/// }
/// ```
///
/// The views keep their order, so VoiceOver reads them as they're written, line by line. It writes nothing to the
/// log.
///
/// Don't use it for a long list: it lays out every view at once, so a long one belongs in a `List` or a lazy grid.
///
/// - Made of: a SwiftUI `Layout`, spaced by the theme's spacing; the views are the caller's.
/// - Used by: ``AddressCard``, ``CartRow``'s controls, ``CollectionCard``'s count,
///   ``InstallmentPlanPicker``'s plan names, ``ProfileCard``'s
///   and ``ProfileTile``'s presence lines, ``QuestionAnswerRow``'s and ``ReviewRow``'s buttons, ``TagList``, and an
///   app's chips, tags, swatches and filters.
public struct FlowStack<Content: View>: View {
    private let alignment: HorizontalAlignment
    private let spacing: KeyPath<Spacing, CGFloat>
    private let lineSpacing: KeyPath<Spacing, CGFloat>?
    private let content: Content

    /// Creates a flow of views.
    ///
    /// - Parameters:
    ///   - alignment: Where each line sits in the width: leading, the default, centre or trailing.
    ///   - spacing: The step of the theme's spacing between views in a line, `\.small` by default.
    ///   - lineSpacing: The step between lines; nil, the default, for the same as `spacing`.
    ///   - content: The views, in order.
    public init(
        alignment: HorizontalAlignment = .leading,
        spacing: KeyPath<Spacing, CGFloat> = \.small,
        lineSpacing: KeyPath<Spacing, CGFloat>? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.alignment = alignment
        self.spacing = spacing
        self.lineSpacing = lineSpacing
        self.content = content()
    }

    @Environment(\.resolvedTheme) private var theme

    /// The flow.
    public var body: some View {
        FlowLayout(
            alignment: FlowAlignment(alignment),
            spacing: theme.spacing[keyPath: spacing],
            lineSpacing: theme.spacing[keyPath: lineSpacing ?? spacing]
        ) {
            content
        }
    }
}

/// Where a flow's lines sit in its width.
enum FlowAlignment: Hashable, Sendable {
    case leading
    case center
    case trailing

    /// The flow alignment of `alignment`: centre and trailing as they are, anything else leading.
    init(_ alignment: HorizontalAlignment) {
        switch alignment {
        case .center: self = .center
        case .trailing: self = .trailing
        default: self = .leading
        }
    }

    /// How far in a line of `lineWidth` starts in a row of `width`.
    func offset(lineWidth: CGFloat, in width: CGFloat) -> CGFloat {
        let room = max(width - lineWidth, 0)
        switch self {
        case .leading: return 0
        case .center: return room / 2
        case .trailing: return room
        }
    }
}

/// The layout behind ``FlowStack``: each view at its ideal size, or at the row's width where it's wider, placed in
/// order and wrapped.
struct FlowLayout: Layout {
    var alignment: FlowAlignment
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrangement(of: subviews, width: proposal.width).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let arrangement = arrangement(of: subviews, width: bounds.width)
        for (subview, frame) in zip(subviews, arrangement.frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    /// The views of `subviews` arranged in rows `width` wide, or in one row when the width isn't given.
    private func arrangement(of subviews: Subviews, width: CGFloat?) -> FlowArrangement {
        let sizes = subviews.map { subview in
            let ideal = subview.sizeThatFits(.unspecified)
            guard let width, width.isFinite, ideal.width > width else { return ideal }
            return subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
        }
        return FlowArrangement(
            sizes: sizes,
            width: width,
            spacing: spacing,
            lineSpacing: lineSpacing,
            alignment: alignment
        )
    }
}

/// Where each view of a flow goes, from the views' sizes alone.
struct FlowArrangement: Equatable {
    /// Each view's frame, in order, from the flow's top-leading corner.
    let frames: [CGRect]
    /// The size the flow takes: as wide as its widest line, and as tall as its lines.
    let size: CGSize

    /// Views of `sizes` placed in order, `spacing` apart, wrapped onto lines `lineSpacing` apart wherever the next
    /// view would pass `width`, each line aligned by `alignment` and its views centred on each other. Without a finite
    /// width, every view sits on one line. A view wider than `width` takes a line of its own, at its own width.
    init(sizes: [CGSize], width: CGFloat?, spacing: CGFloat, lineSpacing: CGFloat, alignment: FlowAlignment) {
        let limit = width.flatMap { $0.isFinite ? $0 : nil } ?? .infinity
        var lines: [[Int]] = []
        var lineWidths: [CGFloat] = []
        for (index, size) in sizes.enumerated() {
            if let last = lineWidths.last, last + spacing + size.width <= limit {
                lines[lines.count - 1].append(index)
                lineWidths[lineWidths.count - 1] = last + spacing + size.width
            } else {
                lines.append([index])
                lineWidths.append(size.width)
            }
        }
        let widest = lineWidths.max() ?? 0
        let alignmentWidth = limit.isFinite ? max(limit, widest) : widest
        var frames = [CGRect](repeating: .zero, count: sizes.count)
        var top: CGFloat = 0
        for (line, lineWidth) in zip(lines, lineWidths) {
            let height = line.map { sizes[$0].height }.max() ?? 0
            var leading = alignment.offset(lineWidth: lineWidth, in: alignmentWidth)
            for index in line {
                let size = sizes[index]
                frames[index] = CGRect(origin: CGPoint(x: leading, y: top + (height - size.height) / 2), size: size)
                leading += size.width + spacing
            }
            top += height + lineSpacing
        }
        self.frames = frames
        size = CGSize(width: widest, height: lines.isEmpty ? 0 : top - lineSpacing)
    }
}

#Preview("Flow stack") {
    ThemesPreview {
        FlowStack {
            ForEach(["Hiking", "Jazz", "Cooking", "Travel", "Photography", "Chess", "Yoga"], id: \.self) { interest in
                Text(verbatim: interest)
            }
        }
        .frame(width: 240)
    }
}
