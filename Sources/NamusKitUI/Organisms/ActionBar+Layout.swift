import SwiftUI

/// Where an action bar's parts go, measured once: one copy of each part, so the app's summary and its own primary keep
/// their identity and state whatever the bar's width. The one owner of the bar's priorities.
///
/// Side by side, the primary and the secondary keep their own widths, each as its own least and ideal widths say, so
/// a system button keeps the width it needs; the leading actions take the room the row leaves beside the summary's
/// ideal width, as icon buttons where they fit and as their menu where they don't; the summary takes the rest. Where
/// the row is short, the summary yields to the buttons down to half the row, then the secondary to the primary, and
/// neither goes under its least width. Without a summary, the buttons share the row. At accessibility text sizes
/// (`stacks`), the leading actions and the summary sit on a row above the buttons, and each button takes a row of its
/// own across the bar, the secondary above the primary, as a word longer than a share of the row would break across
/// lines. The reasons the actions can't be taken sit under it all: the leading actions' only while they show inline,
/// as in their menu each is its item's subtitle.
///
/// It keeps the parts' order, which a right-to-left layout mirrors, and writes nothing to the log.
///
/// - Used by: ``ActionBar``.
struct ActionBarLayout: Layout {
    /// The space between the row's parts, and between its two rows where it stacks.
    let spacing: CGFloat
    /// The space between the row and the reasons under it.
    let reasonSpacing: CGFloat
    /// Whether the parts stack, as at accessibility text sizes.
    let stacks: Bool
    /// Whether the leading actions can show as icon buttons, where the row has room: few enough, each with a symbol.
    let leadingCanShowInline: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        plan(width: proposal.width, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let plan = plan(width: bounds.width, subviews: subviews)
        for placed in plan.placed {
            placed.subview.place(
                at: CGPoint(x: bounds.minX + placed.frame.minX, y: bounds.minY + placed.frame.minY),
                proposal: placed.proposal
            )
        }
    }

    /// Where each part goes in `width`, or at its ideal width where there's none.
    func plan(width: CGFloat?, subviews: Subviews) -> ActionBarPlan {
        let parts = ActionBarParts(subviews)
        let row = rowWidths(width: width, parts: parts)
        var plan = ActionBarPlan()
        var top: CGFloat = 0
        let leading = ActionBarRowPart(parts.leading, width: row.leading, offered: row.leadingProposal)
        let summary = ActionBarRowPart(parts.summary, width: row.summary)
        let secondary = ActionBarRowPart(parts.secondary, width: row.secondary)
        let primary = ActionBarRowPart(parts.primary, width: row.primary)
        if stacks {
            top += plan.row([leading, summary], spacing: spacing, top: top)
            for button in [secondary, primary] {
                let isBelow = top > 0
                let height = plan.row([button], spacing: spacing, top: isBelow ? top + spacing : top)
                top += isBelow && height > 0 ? spacing + height : height
            }
        } else {
            top += plan.row([leading, summary, secondary, primary], spacing: spacing, top: top)
        }
        let reasonWidth = width ?? plan.width
        for (reasons, isShown) in [(parts.leadingReasons, row.isInline), (parts.reasons, true)] {
            guard let reasons else { continue }
            guard isShown else {
                // Clipped to no height: in the menu each reason is its item's subtitle.
                plan.place(reasons, in: CGRect(x: 0, y: top, width: reasonWidth, height: 0), height: 0)
                continue
            }
            let height = reasons.sizeThatFits(ProposedViewSize(width: reasonWidth, height: nil)).height
            top += reasonSpacing
            plan.place(reasons, in: CGRect(x: 0, y: top, width: reasonWidth, height: height), height: nil)
            top += height
        }
        plan.size = CGSize(width: width ?? plan.width, height: top)
        return plan
    }

    /// The width of each of the row's parts in `width`, and whether the leading actions show inline.
    func rowWidths(width: CGFloat?, parts: ActionBarParts) -> ActionBarRowWidths {
        let summaryIdeal = parts.summary.map { $0.sizeThatFits(.unspecified).width } ?? 0
        let buttons = ActionBarButtonWidths(secondary: parts.secondary, primary: parts.primary, spacing: spacing)
        // The leading actions as icon buttons, as their slot measures them with no width to fit, and as their menu.
        let inlineIdeal = parts.leading.map { $0.sizeThatFits(.unspecified).width } ?? 0
        let menuWidth = parts.leading.map { $0.sizeThatFits(ProposedViewSize(width: 0, height: nil)).width } ?? 0
        let gaps = { (count: Int) in CGFloat(max(count - 1, 0)) * spacing }
        let rowParts = [parts.leading != nil, parts.summary != nil]
        guard let width else {
            let isInline = leadingCanShowInline
            return ActionBarRowWidths(
                leading: isInline ? inlineIdeal : menuWidth,
                isInline: isInline,
                summary: summaryIdeal,
                secondary: buttons.secondaryIdeal,
                primary: buttons.primaryIdeal
            )
        }
        // What the rest of the row needs beside the leading actions at their ideal widths.
        let beside = stacks
            ? summaryIdeal + gaps(rowParts.filter(\.self).count)
            : summaryIdeal + buttons.ideal + gaps(rowParts.filter(\.self).count + buttons.count)
        let isInline = parts.leading != nil && leadingCanShowInline && inlineIdeal + beside <= width
        let leading = parts.leading == nil ? 0 : (isInline ? inlineIdeal : menuWidth)
        if stacks {
            // Each button on a row of its own, across the bar; the app's own primary never under its least.
            let summary = max(width - leading - gaps(rowParts.filter(\.self).count), 0)
            return ActionBarRowWidths(
                leading: leading,
                isInline: isInline,
                summary: summary,
                secondary: parts.secondary == nil ? 0 : width,
                primary: parts.primary == nil ? 0 : max(width, buttons.primaryLeast)
            )
        }
        let rest = max(width - leading - gaps(rowParts.filter(\.self).count + buttons.count), 0)
        let buttonsWidth: CGFloat
        if parts.summary == nil {
            buttonsWidth = rest
        } else {
            // The buttons' own widths where they and the summary's fit; else down to half the row, never under the
            // buttons' least.
            let yielded = min(buttons.ideal, max(rest - summaryIdeal, rest / 2))
            buttonsWidth = min(max(yielded, buttons.least), rest)
        }
        let split = buttons.split(buttonsWidth, sharing: parts.summary == nil)
        return ActionBarRowWidths(
            leading: leading,
            isInline: isInline,
            summary: max(rest - buttonsWidth, 0),
            secondary: split.secondary,
            primary: split.primary
        )
    }
}

/// An action bar's padding and spacing where it's drawn: its tokens over the theme's, at the density there.
package struct ActionBarMetrics: Hashable {
    /// The space inside the bar.
    package let padding: Theme.ControlPadding
    /// The space between its summary and actions.
    let spacing: CGFloat

    /// The metrics of an action bar with `tokens` in `theme`.
    package init(_ tokens: ActionBarTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.padding(
            tokens.padding.map { theme.density.padding($0) }
                ?? Theme.ControlPadding(vertical: theme.spacing.medium, horizontal: theme.spacing.large)
        )
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.medium)
    }
}

/// Which of an action bar's parts a view is, as ``ActionBarLayout`` places it.
enum ActionBarPart: Hashable {
    /// The leading actions' slot: icon buttons or their menu.
    case leading
    /// The app's summary.
    case summary
    /// The secondary action's button.
    case secondary
    /// The primary action: the bar's button or the app's own view.
    case primary
    /// The leading actions' reasons, shown only while they show inline.
    case leadingReasons
    /// The secondary and primary actions' reasons.
    case reasons
}

/// The layout value that says which of a bar's parts a view is.
struct ActionBarPartKey: LayoutValueKey {
    static let defaultValue = ActionBarPart.primary
}

extension View {
    /// Marks this view as the bar's `part`, for ``ActionBarLayout``.
    func actionBarPart(_ part: ActionBarPart) -> some View {
        layoutValue(key: ActionBarPartKey.self, value: part)
    }
}

/// A bar's subviews by the part each is.
struct ActionBarParts {
    let leading: LayoutSubview?
    let summary: LayoutSubview?
    let secondary: LayoutSubview?
    let primary: LayoutSubview?
    let leadingReasons: LayoutSubview?
    let reasons: LayoutSubview?

    /// The parts among `subviews`.
    init(_ subviews: LayoutSubviews) {
        func part(_ part: ActionBarPart) -> LayoutSubview? {
            subviews.first { $0[ActionBarPartKey.self] == part }
        }
        leading = part(.leading)
        summary = part(.summary)
        secondary = part(.secondary)
        primary = part(.primary)
        leadingReasons = part(.leadingReasons)
        reasons = part(.reasons)
    }
}

/// The widths of a bar's row parts, and whether its leading actions show inline.
struct ActionBarRowWidths {
    let leading: CGFloat
    let isInline: Bool
    let summary: CGFloat
    let secondary: CGFloat
    let primary: CGFloat

    /// The width the leading actions' slot is offered: the inline buttons' own where they show, so the slot picks
    /// them, and none where they don't, so it falls back to its menu.
    var leadingProposal: CGFloat {
        isInline ? leading : 0
    }
}

/// The least and ideal widths of a bar's buttons, and how a width is split between them.
struct ActionBarButtonWidths {
    let secondaryLeast: CGFloat
    let secondaryIdeal: CGFloat
    let primaryLeast: CGFloat
    let primaryIdeal: CGFloat
    /// How many buttons there are.
    let count: Int

    /// The widths of `secondary` and `primary`, as each measures itself.
    init(secondary: LayoutSubview?, primary: LayoutSubview?, spacing: CGFloat) {
        func widths(_ subview: LayoutSubview?) -> (least: CGFloat, ideal: CGFloat) {
            guard let subview else { return (0, 0) }
            let least = subview.sizeThatFits(ProposedViewSize(width: 0, height: nil)).width
            return (least, max(subview.sizeThatFits(.unspecified).width, least))
        }
        (secondaryLeast, secondaryIdeal) = widths(secondary)
        (primaryLeast, primaryIdeal) = widths(primary)
        count = [secondary, primary].compactMap(\.self).count
    }

    /// Both buttons' ideal widths together.
    var ideal: CGFloat {
        secondaryIdeal + primaryIdeal
    }

    /// Both buttons' least widths together.
    var least: CGFloat {
        secondaryLeast + primaryLeast
    }

    /// `width`, the buttons' together, without the space between them, split between them: where they're `sharing`
    /// the row, evenly, the primary never under its least; else each at its ideal width while they fit, the
    /// secondary yielding first, down to its least. A lone primary takes it all.
    func split(_ width: CGFloat, sharing: Bool) -> (secondary: CGFloat, primary: CGFloat) {
        guard count == 2 else {
            return (0, width)
        }
        if sharing {
            let primary = max(width / 2, primaryLeast)
            return (max(width - primary, 0), primary)
        }
        if width >= ideal {
            return (secondaryIdeal, primaryIdeal)
        }
        let secondary = max(width - primaryIdeal, secondaryLeast)
        return (secondary, max(width - secondary, primaryLeast))
    }
}

/// One of a bar's row parts: its view, where the bar has it, the width it takes, and the width it's offered.
struct ActionBarRowPart {
    let subview: LayoutSubview?
    let width: CGFloat
    let offered: CGFloat

    /// `subview` at `width`, offered `offered` where it's given, else that width.
    init(_ subview: LayoutSubview?, width: CGFloat, offered: CGFloat? = nil) {
        self.subview = subview
        self.width = width
        self.offered = offered ?? width
    }
}

/// Where a bar's parts go: each placed part's frame and what it's offered, and the bar's size.
struct ActionBarPlan {
    /// A part placed at `frame`, offered `proposal`.
    struct Placed {
        let subview: LayoutSubview
        let frame: CGRect
        let proposal: ProposedViewSize
    }

    var placed: [Placed] = []
    var size: CGSize = .zero
    /// The widest any row reaches: the bar's ideal width.
    var width: CGFloat = 0

    /// Places the `parts` the bar has in a row from the leading edge at `top`, each at its width, offered the width
    /// it's given, and centred in the row's height; returns the row's height, 0 where it has none of them.
    mutating func row(_ parts: [ActionBarRowPart], spacing: CGFloat, top: CGFloat) -> CGFloat {
        let present = parts.compactMap { part in part.subview.map { (subview: $0, part: part) } }
        guard !present.isEmpty else { return 0 }
        let sizes = present.map { subview, part in
            subview.sizeThatFits(ProposedViewSize(width: part.offered, height: nil))
        }
        let height = sizes.map(\.height).max() ?? 0
        var leading: CGFloat = 0
        for ((subview, part), size) in zip(present, sizes) {
            let width = max(part.width, size.width)
            let frame = CGRect(x: leading, y: top + (height - size.height) / 2, width: width, height: size.height)
            placed.append(Placed(
                subview: subview,
                frame: frame,
                proposal: ProposedViewSize(width: part.offered, height: size.height)
            ))
            leading += width + spacing
        }
        width = max(width, leading - spacing)
        return height
    }

    /// Places `subview` at `frame`, offered its width and `height`, nil to let it take its own.
    mutating func place(_ subview: LayoutSubview, in frame: CGRect, height: CGFloat?) {
        placed.append(Placed(
            subview: subview,
            frame: frame,
            proposal: ProposedViewSize(width: frame.width, height: height)
        ))
    }
}
