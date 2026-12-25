import NamusKitCore
import SwiftUI

/// A menu that chooses how results are ordered: "Sort: Price: low to high".
///
/// Its button shows the sort symbol and the order chosen, in the accent's text colour, and opens the system's menu,
/// where the orders are listed with a checkmark on the chosen one. At accessibility text sizes the order goes under the
/// symbol, so its words have the button's width. The button's words keep room for the marks Devanagari, Tamil and
/// Telugu draw past their lines. The orders and their words are the app's; the kit does no
/// sorting.
///
/// ```swift
/// SortMenu(
///     options: [
///         SortMenu.Option(id: "relevance", title: Text("Relevance")),
///         SortMenu.Option(id: "priceAscending", title: Text("Price: low to high")),
///         SortMenu.Option(id: "newest", title: Text("Newest first")),
///     ],
///     selection: $order
/// )
/// ```
///
/// VoiceOver reads it as a button, "Sort", with the chosen order as its value, "Price: low to high"; Voice Control
/// answers to "Sort", and the button shows the theme's focus ring under a keyboard. Its symbol and the role of its
/// words come from ``SortMenuTokens``.
///
/// It writes to the log under "ui.sort-menu": at info when it opens, where the platform builds its menu as it opens,
/// and each order a person chooses, by its position, and at debug each change of the order, by a person or by the
/// app. Never an order's words or identifier.
///
/// Don't use it to filter results: filters narrow what shows, and are chosen with chips or a filter sheet. Don't use
/// it for actions: that's a menu of buttons.
///
/// - Made of: a system `Menu` holding an inline `Picker`, and an ``Icon`` with the chosen order in a text role, side
///   by side as ``ResolvedTheme/sideBySideLayout(alignment:spacing:stackedSpacing:stackedAlignment:)`` lays them out,
///   inside a ``TextMarkRoom``.
/// - Used by: an app's results and list headers.
public struct SortMenu: View {
    /// One order results can be sorted in.
    public struct Option: Sendable, Identifiable {
        /// What identifies the order in the selection. The log never writes it.
        public var id: String
        /// The order's words, such as "Price: low to high", in the app's words.
        public var title: Text

        /// Creates an order.
        ///
        /// - Parameters:
        ///   - id: What identifies the order in the selection.
        ///   - title: The order's words, in the app's words.
        public init(id: String, title: Text) {
            self.id = id
            self.title = title
        }
    }

    private let options: [Option]
    private let selection: Binding<String>

    /// Creates a sort menu.
    ///
    /// - Parameters:
    ///   - options: The orders, as the menu lists them.
    ///   - selection: The identifier of the chosen order.
    public init(options: [Option], selection: Binding<String>) {
        self.options = options
        self.selection = selection
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The sort menu.
    public var body: some View {
        let chosen = options.first { $0.id == selection.wrappedValue }?.title
        Menu {
            Picker(selection: chosenBinding) {
                ForEach(options) { option in
                    option.title.tag(option.id)
                }
            } label: {
                Text(SortMenuLook.sortWords)
            }
            .pickerStyle(.inline)
            .onAppear {
                SortMenuEvents(log: log).opened()
            }
        } label: {
            SortMenuLabel(chosen: chosen)
        }
        .menuStyle(.button)
        .buttonStyle(MarkButtonStyle(focusShape: theme.corners.smallControl))
        .viewAccessibility(SortMenuLook.accessibility(chosen: chosen))
        .onChange(of: selection.wrappedValue) { _, id in
            SortMenuEvents(log: log).changed(index: SortMenuLook.index(of: id, in: options))
        }
    }

    /// The selection, writing each order a person chooses to the log, by its position.
    private var chosenBinding: Binding<String> {
        let options = options
        let selection = selection
        let log = log
        return Binding(
            get: { selection.wrappedValue },
            set: { id in
                SortMenuLook.choose(id, in: options, selection: selection, events: SortMenuEvents(log: log))
            }
        )
    }
}

/// What a sort menu shows before it opens: its symbol, then the order chosen, or "Sort" where none of its options is,
/// in the accent's colour; at accessibility text sizes the words go under the symbol, as the kit's parts side by side
/// do, so they have the button's width.
struct SortMenuLabel: View {
    /// The words of the order chosen; nil where none of the options is chosen.
    let chosen: Text?

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let tokens = theme.components.sortMenu
        let layout = theme.sideBySideLayout(spacing: theme.spacing.xSmall, stackedSpacing: theme.spacing.xxSmall)
        layout {
            Icon(systemImage: tokens.systemImage ?? SortMenuLook.symbol, coloring: .inherited)
            (chosen ?? Text(SortMenuLook.sortWords))
                .lineLimit(theme.labelLineLimit)
        }
        .textRole(tokens.textRole ?? .label)
        .foregroundStyle(theme.palette.accent.text)
        .textMarkRoom()
    }
}

/// What a sort menu shows, what VoiceOver hears of it, and what choosing an order does.
enum SortMenuLook {
    /// The menu's symbol, unless the tokens give another.
    static let symbol = "arrow.up.arrow.down"

    /// What VoiceOver hears of the menu: a button named "Sort", with the chosen order as its value. Voice Control
    /// answers to "Sort".
    static func accessibility(chosen: Text?) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.kit(sortWords)),
            value: chosen.map(ViewAccessibility.Words.given),
            inputLabels: [.kit(sortWords)]
        )
    }

    /// "Sort".
    static var sortWords: LocalizedStringResource {
        LocalizedStringResource(
            "Sort",
            bundle: #bundle,
            comment: "The name of a menu that chooses the order results are listed in."
        )
    }

    /// The position of the order `id` among `options`; nil where it isn't one of them.
    static func index(of id: String, in options: [SortMenu.Option]) -> Int? {
        options.firstIndex { $0.id == id }
    }

    /// What choosing the order `id` does: writes its position to `events`, then sets `selection`.
    static func choose(
        _ id: String,
        in options: [SortMenu.Option],
        selection: Binding<String>,
        events: SortMenuEvents
    ) {
        events.chosen(index: index(of: id, in: options))
        selection.wrappedValue = id
    }
}

/// What a sort menu writes to the log, under "ui.sort-menu": the menu opening, the order a person chooses, and each
/// change of the order, by position.
struct SortMenuEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.sort-menu"

    /// Events written to `log`, under the sort menu's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person opened the menu.
    func opened() {
        log.info("opened")
    }

    /// A person chose the order at `index`, or one the menu doesn't list.
    func chosen(index: Int?) {
        if let index {
            log.info("chosen index=\(index)")
        } else {
            log.info("chosen listed=false")
        }
    }

    /// The order changed to the one at `index`, or to one the menu doesn't list, by a person or by the app.
    func changed(index: Int?) {
        if let index {
            log.debug("selection index=\(index)")
        } else {
            log.debug("selection listed=false")
        }
    }
}

#Preview("Sort menu") {
    @Previewable @State var order = "relevance"
    ThemesPreview {
        SortMenu(
            options: [
                SortMenu.Option(id: "relevance", title: Text(verbatim: "Relevance")),
                SortMenu.Option(id: "priceAscending", title: Text(verbatim: "Price: low to high"))
            ],
            selection: $order
        )
    }
}
