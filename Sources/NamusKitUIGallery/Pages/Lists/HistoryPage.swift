import NamusKitCore
import NamusKitUI
import SwiftUI

/// The states history is shown in: the products viewed; one of them removed, with the chance to put it back; nothing
/// viewed yet; and history turned off, what it kept before still there.
enum HistoryState: PageState {
    case items
    case removed
    case empty
    case turnedOff

    static let gallery = HistoryState.items
}

/// The products a person viewed, newest first, each once, whether new ones are kept, and the product removed last,
/// while it can be put back. A value the page keeps; every change a person makes goes through it.
struct BrowsingHistory: Equatable {
    /// A product just removed, and where it was, kept so it can be put back while the page offers to undo.
    struct Removal: Equatable, Identifiable {
        /// The product's identifier.
        let id: String
        /// Its place in the history, from 0.
        let index: Int
    }

    /// The identifiers of the products viewed, newest first.
    private(set) var productIDs: [String]
    /// Whether products viewed are kept: on until a person turns it off. Off, nothing new is kept, and what was kept
    /// stays until it's removed or cleared.
    var isOn = true
    /// The product removed last, while it can still be put back; nil once it's back, or the chance has passed.
    private(set) var removal: Removal?

    /// The history as `state` shows it: six products viewed, or five once one is removed, which can be put back, or
    /// none.
    init(_ state: HistoryState) {
        productIDs = state == .empty ? [] : ["p13", "p01", "p07", "p19", "p24", "p10"]
        switch state {
        case .items, .empty:
            break
        case .removed:
            remove("p01")
        case .turnedOff:
            isOn = false
        }
    }

    /// The products viewed, newest first.
    var products: [SampleProduct] {
        productIDs.map(SampleShop.product)
    }

    /// What the grid shows: the products, or the empty page once there are none.
    var phase: ContentPhase {
        productIDs.isEmpty ? .empty : .loaded
    }

    /// Takes in a person viewing the product `id`: while history is on, it moves to the front, kept once.
    mutating func viewed(_ id: String) {
        guard isOn else { return }
        productIDs.removeAll { $0 == id }
        productIDs.insert(id, at: 0)
    }

    /// Takes the product `id` out of the history, and keeps it, with its place, until ``undoRemove()`` puts it back or
    /// ``keepRemoved()`` lets it go.
    mutating func remove(_ id: String) {
        guard let index = productIDs.firstIndex(of: id) else { return }
        productIDs.remove(at: index)
        removal = Removal(id: id, index: index)
    }

    /// Puts the product removed last back where it was, once, even where it was viewed again since.
    mutating func undoRemove() {
        guard let removal else { return }
        productIDs.removeAll { $0 == removal.id }
        productIDs.insert(removal.id, at: min(removal.index, productIDs.count))
        self.removal = nil
    }

    /// Lets the product removed last go, once the chance to put it back has passed.
    mutating func keepRemoved() {
        removal = nil
    }

    /// Takes every product out of the history, a product removed just before with them; whether it's on stays as it
    /// is.
    mutating func clear() {
        productIDs = []
        removal = nil
    }
}

/// A person's history: the products they viewed, newest first, each with Remove from History in its menu, which can
/// be undone; Clear All, which asks first; and a switch that turns history off, which keeps what was kept and adds
/// nothing new.
///
/// It fills the grid template with ``ProductCard``s whose menus end in the page's Remove from History, a ``ListRow``
/// with a switch in the template's top bar, so it's there with products or without, a ``SectionHeader`` that counts
/// them and offers Clear All, and an ``EmptyState`` that says whether nothing was viewed or history is off. A product
/// removed shows the kit's ``Toast``, whose Undo puts it back where it was. Opening a product moves it to the front.
/// Clearing the history and turning it off or on are the page's own actions, which no component writes: it writes them
/// under "ui.page", how many products it cleared and whether history is on, never which products.
struct HistoryPage: View {
    @State private var history: BrowsingHistory
    @State private var opened: String?
    @State private var isClearing = false
    @EnvironmentLog private var log

    /// History in `state`. The state sets the page up once, as it opens; the shell draws a state it switches to
    /// afresh, with `.id(state)`.
    init(state: HistoryState) {
        _history = State(initialValue: BrowsingHistory(state))
    }

    /// Clears `history` once a person confirms it, and writes how many products it cleared to `events`.
    static func clear(_ history: inout BrowsingHistory, events: PageEvents) {
        events.historyCleared(count: history.productIDs.count)
        history.clear()
    }

    /// Turns `history` on or off as a person sets its switch, and writes the change to `events`; a set to what it is
    /// writes nothing.
    static func turn(_ history: inout BrowsingHistory, on isOn: Bool, events: PageEvents) {
        guard history.isOn != isOn else { return }
        history.isOn = isOn
        events.historyToggled(isOn: isOn)
    }

    /// Remove from History, for the card of the product `id`: it takes the product out of `history`, which keeps it
    /// for the toast's Undo.
    static func removal(of id: String, from history: Binding<BrowsingHistory>) -> MenuAction {
        MenuAction(id: "removeFromHistory", String("Remove from History"), systemImage: "minus.circle") {
            history.wrappedValue.remove(id)
        }
    }

    var body: some View {
        GridTemplate(phase: history.phase) {
            ForEach(history.products) { product in
                ProductCard(
                    product.summary,
                    menuItems: [Self.removal(of: product.id, from: $history)],
                    onOpen: { open(product.id) }
                )
            }
        } filters: {
            Toggle(isOn: keepsHistory) {
                ListRow(
                    Text(verbatim: "Keep History"),
                    subtitle: history.isOn ? nil : Text(verbatim: "Products you view now aren't added.")
                )
            }
            .toggleStyle(.switch)
        } header: {
            SectionHeader(
                Text(verbatim: "Recently Viewed"),
                count: history.productIDs.count,
                actionTitle: Text(verbatim: "Clear All")
            ) {
                isClearing = true
            }
        } empty: {
            if history.isOn {
                EmptyState(
                    Text(verbatim: "Nothing viewed yet"),
                    systemImage: "clock",
                    description: Text(verbatim: "Products you open show here, the newest first.")
                )
            } else {
                EmptyState(
                    Text(verbatim: "History is off"),
                    systemImage: "clock",
                    description: Text(verbatim: "Turn on Keep History to see the products you open here.")
                )
            }
        }
        .toast(item: removal) { _ in
            Toast(String("Removed from History"), actionTitle: String("Undo")) {
                history.undoRemove()
            }
        }
        .navigationTitle(Text(verbatim: "History"))
        .navigationDestination(item: $opened) { id in
            ProductDetailPage(state: .variants, product: SampleShop.product(id))
        }
        .confirmationDialog(String("Clear your history?"), isPresented: $isClearing, titleVisibility: .visible) {
            Button(String("Clear History"), role: .destructive) {
                Self.clear(&history, events: PageEvents(log: log))
            }
            Button(String("Cancel"), role: .cancel) {}
        } message: {
            Text(verbatim: "Every product you viewed goes from this list.")
        }
    }

    /// The history's switch: on while products viewed are kept; a person's change goes through ``turn(_:on:events:)``.
    private var keepsHistory: Binding<Bool> {
        Binding {
            history.isOn
        } set: { isOn in
            Self.turn(&history, on: isOn, events: PageEvents(log: log))
        }
    }

    /// The product removed last, for the toast that offers to put it back; the toast going lets it go.
    private var removal: Binding<BrowsingHistory.Removal?> {
        Binding {
            history.removal
        } set: { removal in
            if removal == nil {
                history.keepRemoved()
            }
        }
    }

    /// Opens the product `id`, which moves it to the front of the history while it's on.
    private func open(_ id: String) {
        history.viewed(id)
        opened = id
    }
}

#Preview("History") {
    PagePreview(.history) { (state: HistoryState) in
        HistoryPage(state: state)
    }
}
