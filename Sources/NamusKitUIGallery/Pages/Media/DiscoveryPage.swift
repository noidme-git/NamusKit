import NamusKitUI
import SwiftUI

/// The states a deck of profiles is shown in: ten profiles to swipe through; one passed, ready to undo; a boost
/// running; today's highlights spent; everyone seen; offline with the profiles it last had; a failed load; and
/// loading.
enum DiscoveryState: PageState {
    case deck
    case undo
    case boosted
    case noHighlights
    case empty
    case offline
    case failed
    case loading

    static let gallery = DiscoveryState.deck
}

/// What a deck of profiles can be narrowed to.
enum DiscoveryFilter: String, CaseIterable {
    case verified
    case onlineNow
    case newHere
    case nearby

    /// How far away a person nearby is, at most, in kilometres.
    static let nearbyKilometres: Double = 10

    /// The filters as a chip group offers them.
    static let options = allCases.map { filter in
        FilterFacet.Option(id: filter.rawValue, title: Text(verbatim: PageNames.words(filter.rawValue)))
    }

    /// Whether the filter lets `person` through.
    func admits(_ person: SampleProfile) -> Bool {
        switch self {
        case .verified: !person.verifications.isEmpty
        case .onlineNow: person.presence == .online
        case .newHere: person.isNew
        case .nearby: (person.kilometres ?? .infinity) <= Self.nearbyKilometres
        }
    }
}

/// What the empty state of a deck of profiles offers once everyone the filters let through is swiped.
enum DiscoveryEmptyAction: Hashable {
    /// Brings back the profile swiped last, as the bar's undo does.
    case undo
    /// Clears the filters, so everyone they left out shows.
    case clearFilters
}

/// What a person does in a deck of profiles: the filters chosen, every swipe in order, today's highlights and the
/// boosts left as the app counts them, and when the last boost ends. A value the page keeps; the deck tells it each
/// swipe and undo, and the bar's boost goes through it. Whether a boost runs, and how much of it is left, are worked
/// out for the moment asked about, which the page's ``schedule`` sets as it draws the bar.
struct DiscoveryDeck: Equatable {
    /// How long a boost runs: half an hour.
    static let boostLength: TimeInterval = 30 * 60

    /// The filters chosen, by their identifiers.
    var filters: Set<String> = []
    /// Every swipe, oldest first.
    private(set) var swipes: [CardSwipe<String>] = []
    /// The highlights left today.
    private(set) var highlights: Quota
    /// The boosts left this week.
    private(set) var boosts: Quota
    /// Whether the deck shows again to bring back the profile swiped last, as the empty state's undo asks, until the
    /// deck takes that swipe back.
    private(set) var isBringingBack = false
    /// When the boost started last ends, or ended; nil before any.
    private var boostEnds: Date?
    private var loadPhase = ContentPhase.loaded

    /// The deck in `state`, at `now`: the moment its allowances renew from and a running boost ends from.
    init(_ state: DiscoveryState, now: Date) {
        let hour: TimeInterval = 3_600
        highlights = .limited(
            remaining: state == .noHighlights ? 0 : 2,
            total: 5,
            renewalDate: now.addingTimeInterval(14 * hour)
        )
        boosts = .limited(
            remaining: state == .boosted ? 0 : 1,
            total: 1,
            renewalDate: now.addingTimeInterval(150 * hour)
        )
        switch state {
        case .deck, .noHighlights:
            break
        case .undo:
            swipes = [CardSwipe(id: SamplePeople.everyone[0].id, direction: .left, kind: .pass)]
        case .boosted:
            boostEnds = now.addingTimeInterval(18 * 60)
        case .empty:
            swipes = SamplePeople.everyone.map { CardSwipe(id: $0.id, direction: .left, kind: .pass) }
        case .offline:
            loadPhase = .offline(lastUpdated: now.addingTimeInterval(-20 * 60))
        case .failed:
            loadPhase = .failed
        case .loading:
            loadPhase = .loading
        }
    }

    /// The profiles the filters let through, in the deck's order; the deck keeps those swiped off itself.
    var profiles: [SampleProfile] {
        let chosen = DiscoveryFilter.allCases.filter { filters.contains($0.rawValue) }
        return SamplePeople.everyone.filter { person in chosen.allSatisfy { $0.admits(person) } }
    }

    /// What the page shows: the deck, its empty state once everyone the filters let through is swiped and none is on
    /// its way back, or the load's phase.
    var phase: ContentPhase {
        switch loadPhase {
        case .loaded, .offline:
            let swiped = Set(swipes.map(\.id))
            let isSpent = !isBringingBack && profiles.allSatisfy { swiped.contains($0.id) }
            return isSpent ? .empty : loadPhase
        case .loading, .empty, .failed:
            return loadPhase
        }
    }

    /// What the empty state offers: undo while the deck can bring back the profile swiped last, so a mistaken last
    /// swipe can be undone as any other, and Clear Filters while filters narrow the deck.
    func emptyActions(canUndo: Bool) -> [DiscoveryEmptyAction] {
        (canUndo ? [.undo] : []) + (filters.isEmpty ? [] : [.clearFilters])
    }

    /// What each way of swiping means: left passes, right likes, and up highlights while one is left today.
    var directions: [SwipeDirection: SwipeActionBar.Kind] {
        var directions: [SwipeDirection: SwipeActionBar.Kind] = [.left: .pass, .right: .like]
        if !highlights.isExhausted {
            directions[.up] = .highlight
        }
        return directions
    }

    /// Whether a boost runs at `date`: started, and short of its half hour.
    func isBoosting(at date: Date) -> Bool {
        boostEnds.map { date < $0 } ?? false
    }

    /// How much of the boost running at `date` is left, from one to none; nil while none runs.
    func boostProgress(at date: Date) -> Double? {
        guard let boostEnds, date < boostEnds else { return nil }
        return min(boostEnds.timeIntervalSince(date) / Self.boostLength, 1)
    }

    /// When the page draws the bar again: as it shows, then each whole minute counted back from a running boost's end,
    /// and at the end, so the boost's ring drains as it runs and goes as it ends. With no boost running, only as it
    /// shows.
    var schedule: CountdownSchedule {
        CountdownSchedule(end: boostEnds ?? .distantPast, step: .minute)
    }

    /// The bar's buttons at `date`: undo once a swipe can be undone, highlight while one is left, and a boost while
    /// none runs and one is left, with the allowances and the share of a boost left.
    func actions(canUndo: Bool, at date: Date) -> [SwipeActionBar.Action] {
        [
            SwipeActionBar.Action(.pass),
            SwipeActionBar.Action(.undo, isEnabled: canUndo),
            SwipeActionBar.Action(.highlight, quota: highlights, isEnabled: !highlights.isExhausted),
            SwipeActionBar.Action(.like),
            SwipeActionBar.Action(
                .boost,
                quota: boosts,
                effectProgress: boostProgress(at: date),
                isEnabled: !isBoosting(at: date) && !boosts.isExhausted
            )
        ]
    }

    /// Keeps a swipe the deck made; a highlight takes one of today's.
    mutating func record(_ swipe: CardSwipe<String>) {
        swipes.append(swipe)
        if swipe.kind == .highlight {
            highlights = Self.adding(-1, to: highlights)
        }
    }

    /// Forgets a swipe the deck undid; an undone highlight gives today's back.
    mutating func takeBack(_ swipe: CardSwipe<String>) {
        guard let index = swipes.lastIndex(of: swipe) else { return }
        swipes.remove(at: index)
        isBringingBack = false
        if swipe.kind == .highlight {
            highlights = Self.adding(1, to: highlights)
        }
    }

    /// Shows the deck again from its empty state, to bring back the profile swiped last: the deck's own undo then
    /// takes the swipe back, as the bar's does. Nothing before a swipe.
    mutating func bringBack() {
        guard !swipes.isEmpty else { return }
        isBringingBack = true
    }

    /// Starts a boost at `date`, the moment the person asks for it, while none runs and one is left: it runs for
    /// ``boostLength`` from then.
    mutating func boost(at date: Date) {
        guard !isBoosting(at: date), !boosts.isExhausted else { return }
        boosts = Self.adding(-1, to: boosts)
        boostEnds = date.addingTimeInterval(Self.boostLength)
    }

    /// Loads the deck again, after a failure.
    mutating func reload() {
        loadPhase = .loaded
    }

    /// `quota` with `change` more left: unlimited stays so.
    private static func adding(_ change: Int, to quota: Quota) -> Quota {
        guard case .limited(let remaining, let total, let renewalDate, let endDate) = quota else { return quota }
        return .limited(remaining: remaining + change, total: total, renewalDate: renewalDate, endDate: endDate)
    }
}

/// A deck of profiles people swipe through one at a time: left to pass, right to like and up to highlight, with undo
/// for the last swipe, filters at the top, and a bar of the same actions for people who don't swipe, with today's
/// highlights and a boost as their real allowances. A boost runs for half an hour from the moment it's tapped, its
/// ring draining as the time passes; once it ends, the ring goes.
///
/// It fills the discovery template with a ``CardStack`` of ``ProfileCard``s, whose View Profile opens the person's
/// page; a ``SwipeActionBar`` of pass, undo, highlight, like and boost, which ask the deck to swipe as a finger
/// would, drawn at each moment of the deck's ``DiscoveryDeck/schedule``; a ``ChipGroup`` of filters on one scrolling
/// line; and ``EmptyState``s for everyone seen and for a failure.
/// Everyone seen offers Undo while the last swipe can be undone, so a mistaken last pass is undone as any other: the
/// deck shows again and brings the profile back. The directions are physical, the same in right-to-left languages.
/// Where motion is reduced, the deck's cards fade as its own motion says; the page adds none.
struct DiscoveryPage: View {
    @State private var deck: DiscoveryDeck
    @State private var stack: CardStackState<String>
    @State private var opened: String?

    /// The deck in `state`, at `now`. The state sets the page up once, as it opens; the shell draws a state it switches
    /// to afresh, with `.id(state)`.
    init(state: DiscoveryState, now: Date = .now) {
        let deck = DiscoveryDeck(state, now: now)
        _deck = State(initialValue: deck)
        // The sample opens partway through a session, as an app's deck only ever is after its person swiped.
        _stack = State(initialValue: CardStackState(swipes: deck.swipes))
    }

    var body: some View {
        DiscoveryTemplate(phase: deck.phase) {
            CardStack(deck.profiles, state: stack, directions: deck.directions) { swipe in
                deck.record(swipe)
            } onUndo: { swipe in
                deck.takeBack(swipe)
            } card: { person in
                ProfileCard(person.summary()) {
                    opened = person.id
                }
            } empty: {
                EmptyView()
            }
            .onAppear {
                // The deck shows again for the empty state's undo: it brings the profile back once it's drawn.
                if deck.isBringingBack {
                    stack.undo()
                }
            }
        } actions: {
            TimelineView(deck.schedule) { context in
                SwipeActionBar(actions: deck.actions(canUndo: stack.canUndo, at: context.date)) { kind in
                    if kind == .boost {
                        deck.boost(at: .now)
                    } else {
                        stack.perform(kind)
                    }
                }
            }
        } header: {
            ChipGroup(
                Text(verbatim: "Show"),
                options: DiscoveryFilter.options,
                selection: $deck.filters,
                layout: .scrolling
            )
        } empty: {
            EmptyState(
                Text(verbatim: "You've seen everyone for now"),
                systemImage: "person.2",
                description: Text(verbatim: deck.filters.isEmpty
                    ? "New people join every day. Come back later to see them."
                    : "Try fewer filters to see more people.")
            ) {
                let actions = deck.emptyActions(canUndo: stack.canUndo)
                if actions.contains(.undo) {
                    Button { deck.bringBack() } label: { Text(verbatim: "Undo") }
                }
                if actions.contains(.clearFilters) {
                    Button { deck.filters = [] } label: { Text(verbatim: "Clear Filters") }
                }
            }
        } failure: {
            EmptyState(
                failure: Text(verbatim: "Couldn't load profiles"),
                description: Text(verbatim: "Check your connection, then try again.")
            ) {
                deck.reload()
            }
        }
        .navigationTitle(Text(verbatim: "Discover"))
        .navigationDestination(item: $opened) { id in
            ProfileDetailPage(person: SamplePeople.person(id))
        }
    }
}

#Preview("Discovery") {
    PagePreview(.discovery) { (state: DiscoveryState) in
        DiscoveryPage(state: state)
    }
}
