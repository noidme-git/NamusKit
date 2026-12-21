import NamusKitCore
import SwiftUI

extension ContainerValues {
    /// Whether one of a ``GridTemplate``'s items lays out across the grid's width, as a row of its own between the
    /// cards before and after it, rather than in one of its columns.
    @Entry var spansGrid = false
}

extension View {
    /// Lays this view across a ``GridTemplate``'s width, as a row of its own between the cards before and after it,
    /// rather than in one of the grid's columns: a row among the cards, such as a shelf of related items or a banner
    /// between results.
    ///
    /// ```swift
    /// GridTemplate {
    ///     ForEach(feed.entries) { entry in
    ///         switch entry {
    ///         case .product(let product): ProductCard(product)
    ///         case .shelf(let shelf): Shelf(shelf.title, items: shelf.products) { ProductCard($0) }.gridFullWidth()
    ///         }
    ///     }
    /// }
    /// ```
    ///
    /// The grid stays lazy: the cards on either side keep their columns, and VoiceOver reads the row in its place
    /// among them. Outside a grid template it changes nothing.
    ///
    /// - Parameter isFullWidth: Whether the view spans the grid: true by default, so the app can pass a flag of its
    ///   own.
    /// - Made of: a value the grid template reads from its items.
    /// - Used by: an app's rows among a grid's cards.
    public func gridFullWidth(_ isFullWidth: Bool = true) -> some View {
        containerValue(\.spansGrid, isFullWidth)
    }
}

/// A stretch of a grid's items: cards laid out in the grid's columns, or one item across the grid's width.
///
/// A run is known by the app's own identity of the items around it, never by their positions: a row across the grid by
/// its item, the cards after it by that row, and the cards before the first row as the leading run. So cards added or
/// taken away at the top, or at either end of a run, leave every run, and the state of the cards in it, as they were,
/// and a run of cards never takes a row's place under the same identity.
struct GridTemplateRun<ItemID: Hashable>: Identifiable {
    /// What a run lays out.
    enum Kind: Equatable {
        /// The items at these positions, in the grid's columns.
        case cards(Range<Int>)
        /// The item at this position, across the grid's width.
        case fullWidth(Int)
    }

    /// How the grid knows a run from one drawing to the next.
    enum Identity: Hashable {
        /// The cards before the first row across the grid, or all of them where there's none.
        case leading
        /// The cards after the row across the grid that the app knows by this identity.
        case after(ItemID)
        /// The row across the grid that the app knows by this identity.
        case row(ItemID)
    }

    /// How the grid knows it.
    let id: Identity
    /// What it lays out.
    let kind: Kind
}

extension GridTemplateLook {
    /// What VoiceOver hears of a module: a group of its own, whose parts keep their own labels and traits.
    static let moduleAccessibility = ViewAccessibility(element: .container)

    /// The runs a grid's items make, in order, where `ids` are the app's identities of the items and `spanning` says,
    /// item by item, whether each lays out across the grid's width: the items between two such rows share the columns,
    /// and no run is empty.
    static func runs<ItemID: Hashable>(ids: [ItemID], spanning: [Bool]) -> [GridTemplateRun<ItemID>] {
        var runs: [GridTemplateRun<ItemID>] = []
        var start = 0
        var cardsID = GridTemplateRun<ItemID>.Identity.leading
        for (position, spans) in zip(spanning.indices, spanning) where spans {
            if start < position {
                runs.append(GridTemplateRun(id: cardsID, kind: .cards(start..<position)))
            }
            runs.append(GridTemplateRun(id: .row(ids[position]), kind: .fullWidth(position)))
            cardsID = .after(ids[position])
            start = position + 1
        }
        if start < spanning.count {
            runs.append(GridTemplateRun(id: cardsID, kind: .cards(start..<spanning.count)))
        }
        return runs
    }

    /// The space a module keeps below it, in a stack that puts `gutter` between its parts, so modules stand a group's
    /// space apart, `spacing.xLarge`, from each other and from what follows them.
    static func spaceBelowModule(spacing: Spacing, gutter: CGFloat) -> CGFloat {
        max(spacing.xLarge - gutter, 0)
    }
}

/// A grid's modules, each of the app's views its own: stacked a group's space apart, each a group VoiceOver reads on
/// its own, and written once, by its position, as it first comes into view.
struct GridTemplateModules<Modules: View>: View {
    let modules: Modules
    let gutter: CGFloat
    let seen: GridTemplateModulesSeen

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    var body: some View {
        Group(subviews: modules) { modules in
            ForEach(Array(modules.enumerated()), id: \.element.id) { position, module in
                module
                    .viewAccessibility(GridTemplateLook.moduleAccessibility)
                    .padding(.bottom, GridTemplateLook.spaceBelowModule(spacing: theme.spacing, gutter: gutter))
                    .onAppear {
                        if seen.appeared(position) {
                            GridTemplateEvents(log: log).moduleVisible(index: position)
                        }
                    }
            }
        }
    }
}

/// Which of a grid's modules came into view since the grid appeared, so each is written once however often it comes
/// back into view, or the grid shows its cards again after a refresh.
@MainActor
final class GridTemplateModulesSeen {
    private var positions: Set<Int> = []

    /// The module at `position` came into view: true the first time.
    func appeared(_ position: Int) -> Bool {
        positions.insert(position).inserted
    }
}
