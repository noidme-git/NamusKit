import NamusKitCore
import NamusKitUI
import SwiftUI

/// The states a person's saved lists are shown in: their lists; one opened that only they see; one opened that's
/// shared with two people; and nothing saved yet.
enum WishlistState: PageState {
    case lists
    case privateList
    case sharedList
    case empty

    static let gallery = WishlistState.lists
}

/// A list of saved products: its name, the products in it, the newest first, what each cost when it was saved where
/// that was more than now, and the people it's shared with.
struct SavedList: Identifiable, Equatable {
    /// The list's identifier.
    let id: String
    /// What the person called it.
    let name: String
    /// The identifiers of the products in it, the newest first.
    var productIDs: [String]
    /// What a product cost when it was saved, in rupees, for each product whose price dropped since.
    let savedPrices: [String: Decimal]
    /// The identifiers of the people it's shared with; none while only the person sees it.
    var sharedWith: Set<String> = []

    /// Whether people other than its owner see it.
    var isShared: Bool {
        !sharedWith.isEmpty
    }

    /// The products in it, the newest first.
    var products: [SampleProduct] {
        productIDs.map(SampleShop.product)
    }

    /// Its covers: the first products' photos.
    var covers: [ImageReference] {
        productIDs.prefix(4).map { ImageReference(id: $0) }
    }

    /// Who sees it, as its header says: only its owner, or the people it's shared with, by name, in the order the
    /// friends are listed, joined as `locale`'s language joins a list.
    func audience(in locale: Locale) -> String {
        let names = Wishlists.friends.filter { sharedWith.contains($0.id) }.map(\.name)
        guard !names.isEmpty else { return "Only you can see this list" }
        return "Shared with \(names.formatted(.list(type: .and).locale(locale)))"
    }

    /// The product `id` as a line saved for later, with the price it was saved at, where its price dropped since it
    /// was saved; nil where it didn't, or isn't in the list.
    func priceDrop(of id: String) -> CartContents.Item? {
        let product = SampleShop.product(id)
        guard productIDs.contains(id), let saved = savedPrices[id], saved > product.price else { return nil }
        return CartContents.Item(product: product, previousPrice: saved)
    }
}

/// A person's saved lists, the one the page opened, where it opened one, and the products moved from them to the cart.
/// A value the page keeps; every change a person makes goes through it.
struct Wishlists: Equatable {
    /// The people a list can be shared with.
    static let friends = [
        PeoplePicker.Person(id: "asha", name: "Asha Rao"),
        PeoplePicker.Person(id: "ravi", name: "Ravi Kumar"),
        PeoplePicker.Person(id: "kiran", name: "Kiran Shah"),
        PeoplePicker.Person(id: "nisha", name: "Nisha Iyer")
    ]

    /// The lists, the newest first.
    private(set) var lists: [SavedList]
    /// The identifier of the list the page opened; nil for the lists themselves.
    let openedID: String?
    /// The identifiers of the products moved from a list to the cart, in the order they were moved, each once.
    private(set) var cart: [String] = []

    /// The lists as `state` shows them.
    init(_ state: WishlistState) {
        lists = state == .empty ? [] : [
            SavedList(
                id: "wishlist",
                name: "Wishlist",
                productIDs: ["p13", "p05", "p01", "p24", "p17", "p03"],
                savedPrices: ["p13": 3_199, "p05": 2_499]
            ),
            SavedList(
                id: "gifts",
                name: "Gift ideas",
                productIDs: ["p17", "p15", "p21", "p08"],
                savedPrices: ["p15": 1_099],
                sharedWith: ["asha", "ravi"]
            ),
            SavedList(id: "home", name: "Home refresh", productIDs: ["p10", "p12", "p11"], savedPrices: [:])
        ]
        openedID = switch state {
        case .privateList: "wishlist"
        case .sharedList: "gifts"
        case .lists, .empty: nil
        }
    }

    /// The list the page opened.
    var opened: SavedList? {
        openedID.flatMap(list)
    }

    /// What the page shows: the lists, or the empty page while there are none.
    var phase: ContentPhase {
        lists.isEmpty ? .empty : .loaded
    }

    /// The list with the identifier `id`.
    func list(_ id: String) -> SavedList? {
        lists.first { $0.id == id }
    }

    /// Takes the product `productID` out of the list `listID`; the rest keep their order.
    mutating func remove(_ productID: String, from listID: String) {
        guard let index = lists.firstIndex(where: { $0.id == listID }) else { return }
        lists[index].productIDs.removeAll { $0 == productID }
    }

    /// Moves the product `productID` from the list `listID` to the cart: out of the list, the rest keeping their order,
    /// and into the cart, where it isn't already.
    mutating func moveToCart(_ productID: String, from listID: String) {
        guard list(listID)?.productIDs.contains(productID) == true else { return }
        remove(productID, from: listID)
        if !cart.contains(productID) {
            cart.append(productID)
        }
    }

    /// Shares the list `listID` with `people` as well as those who see it already.
    mutating func share(_ listID: String, with people: Set<String>) {
        guard let index = lists.firstIndex(where: { $0.id == listID }) else { return }
        lists[index].sharedWith.formUnion(people)
    }
}

/// A person's saved lists: each a ``CollectionCard`` with its covers, how many products it holds and whether it's
/// shared, which opens the list or shares it; then one list, its products as ``ProductCard``s whose heart takes them
/// out of it.
///
/// Both fill the grid template. A product whose price dropped since it was saved shows in its place as a ``CartRow``
/// saved for later, across the grid, whose line says the price it dropped from, with Move to Cart, which moves it out
/// of the list into the cart, and Remove. A list's
/// ``SectionHeader`` says who sees it and offers Share, which, as a card's Share does, opens a ``PeoplePicker`` of the
/// person's friends over an ``ActionBar`` whose Share shares the list with those chosen. With no list, an
/// ``EmptyState`` says how to save a product. The page writes one action of its own under "ui.page": a list shared,
/// with how many people, never whom or which list.
struct WishlistPage: View {
    @State private var wishlists: Wishlists
    @State private var opened: String?
    @State private var sharing: Opened<SavedList>?

    @EnvironmentLog private var log

    /// The lists in `state`. The state sets the page up once, as it opens; the shell draws a state it switches to
    /// afresh, with `.id(state)`.
    init(state: WishlistState) {
        _wishlists = State(initialValue: Wishlists(state))
    }

    /// Shares the list `id` in `wishlists` with `people`, once a person confirms it, and writes how many to `events`;
    /// sharing with no one does nothing.
    static func share(_ wishlists: inout Wishlists, list id: String, with people: Set<String>, events: PageEvents) {
        guard !people.isEmpty else { return }
        wishlists.share(id, with: people)
        events.listShared(count: people.count)
    }

    var body: some View {
        Group {
            if let list = wishlists.opened {
                SavedListGrid(wishlists: $wishlists, listID: list.id) { sharing = Opened(list) }
            } else {
                lists
            }
        }
        .sheet(item: $sharing) { opened in
            WishlistShareSheet(list: opened.value) { people in
                Self.share(&wishlists, list: opened.id, with: people, events: PageEvents(log: log))
                sharing = nil
            }
        }
    }

    /// The person's lists, each opening its own grid.
    private var lists: some View {
        GridTemplate(phase: wishlists.phase) {
            ForEach(wishlists.lists) { list in
                CollectionCard(
                    Text(verbatim: list.name),
                    count: list.productIDs.count,
                    covers: list.covers,
                    isShared: list.isShared,
                    onOpen: { opened = list.id },
                    onShare: { sharing = Opened(list) }
                )
            }
        } header: {
            CountText(wishlists.lists.count) { count in
                Text(verbatim: count == 1 ? "list" : "lists")
            }
            .textRole(.secondary)
        } empty: {
            EmptyState(
                Text(verbatim: "Nothing saved yet"),
                systemImage: "heart",
                description: Text(verbatim: "Tap the heart on a product to save it to a list.")
            )
        }
        .navigationTitle(Text(verbatim: "Wishlists"))
        .navigationDestination(item: $opened) { id in
            SavedListGrid(wishlists: $wishlists, listID: id) {
                if let list = wishlists.list(id) {
                    sharing = Opened(list)
                }
            }
        }
    }
}

/// One saved list: its products, the newest first, as cards whose heart takes them out of it, and, where a price
/// dropped since it was saved, as a line saved for later across the grid; under a header that says who sees it and
/// offers Share.
private struct SavedListGrid: View {
    @Binding var wishlists: Wishlists
    let listID: String
    let share: () -> Void

    @State private var opened: String?

    @Environment(\.locale) private var locale

    var body: some View {
        let list = wishlists.list(listID)
        GridTemplate(phase: list?.productIDs.isEmpty == false ? .loaded : .empty) {
            ForEach(list?.products ?? []) { product in
                if let drop = list?.priceDrop(of: product.id) {
                    CartRow(
                        savedForLater: drop.line,
                        onMoveToCart: { wishlists.moveToCart(product.id, from: listID) },
                        onRemove: { wishlists.remove(product.id, from: listID) }
                    )
                    .gridFullWidth()
                } else {
                    ProductCard(product.summary, isSaved: isSaved(product.id), onOpen: { opened = product.id })
                }
            }
        } header: {
            SectionHeader(
                Text(verbatim: list?.audience(in: locale) ?? ""),
                actionTitle: Text(verbatim: "Share"),
                action: share
            )
        } empty: {
            EmptyState(
                Text(verbatim: "This list is empty"),
                systemImage: "heart",
                description: Text(verbatim: "Products you save to it show here, the newest first.")
            )
        }
        .navigationTitle(Text(verbatim: list?.name ?? ""))
        .navigationDestination(item: $opened) { id in
            ProductDetailPage(state: .variants, product: SampleShop.product(id))
        }
    }

    /// The product `id`'s heart: on while it's in the list; turned off, it takes the product out.
    private func isSaved(_ id: String) -> Binding<Bool> {
        Binding {
            wishlists.list(listID)?.productIDs.contains(id) == true
        } set: { isSaved in
            if !isSaved {
                wishlists.remove(id, from: listID)
            }
        }
    }
}

/// Sharing a list: the person's friends to choose from, those who see it already among them, over Share, which shares
/// it with those chosen.
private struct WishlistShareSheet: View {
    let list: SavedList
    let share: (Set<String>) -> Void

    @State private var chosen: Set<String> = []

    var body: some View {
        PeoplePicker(Text(verbatim: "Share \(list.name) with"), people: people, selection: $chosen)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ActionBar(primary: BarAction(String("Share"), isEnabled: !chosen.isEmpty) {
                    share(chosen)
                })
            }
    }

    /// The friends, each who sees the list already saying so.
    private var people: [PeoplePicker.Person] {
        Wishlists.friends.map { friend in
            var person = friend
            if list.sharedWith.contains(friend.id) {
                person.disabledReason = Text(verbatim: "Already sees this list")
            }
            return person
        }
    }
}

#Preview("Wishlist") {
    PagePreview(.wishlist) { (state: WishlistState) in
        WishlistPage(state: state)
    }
}
