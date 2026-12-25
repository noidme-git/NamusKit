import Foundation
import NamusKitListings
import NamusKitModeration
import Testing

/// The moves that take a listing through its life: the standard table, the moves each mover may make, an app's own
/// changes to the table, and what the owner may do with one listing at a moment.
struct ListingLifecycleTests {
    typealias State = Listing.State
    typealias Move = Listing.Move

    /// The standard table, written out: from each state, the states each move may lead to. A move missing from a
    /// state's row isn't allowed from it.
    static let standardTable: [State: [Move: Set<State>]] = [
        .draft: [.submit: [.inReview, .live], .edit: [.draft]],
        .inReview: [.edit: [.inReview], .approve: [.live], .reject: [.rejected]],
        .live: [
            .edit: [.live, .inReview], .pause: [.paused], .close: [.closed], .remove: [.removed], .expire: [.expired]
        ],
        .paused: [
            .resume: [.live, .inReview], .edit: [.paused, .inReview], .close: [.closed], .remove: [.removed],
            .expire: [.expired]
        ],
        .expired: [.renew: [.inReview, .live], .edit: [.expired]],
        .rejected: [.edit: [.rejected], .submit: [.inReview, .live], .appeal: [.inReview]],
        .removed: [.appeal: [.inReview], .reinstate: [.live]],
        .closed: [:]
    ]

    /// Every state with every move, so each pair is checked against the table.
    static let pairs = State.allCases.flatMap { state in Move.allCases.map { (state, $0) } }

    @Test("The standard table allows each move from the states the written table gives, and no others")
    func standardAllows() {
        for (state, move) in Self.pairs {
            let expected = Self.standardTable[state]?[move] != nil
            #expect(ListingLifecycle.standard.allows(move, from: state) == expected, "\(move) from \(state)")
        }
    }

    @Test("The standard table's moves lead to the states the written table gives, and to none when not allowed")
    func standardResults() {
        for (state, move) in Self.pairs {
            let expected = Self.standardTable[state]?[move] ?? []
            #expect(ListingLifecycle.standard.states(after: move, from: state) == expected, "\(move) from \(state)")
        }
    }

    @Test("Each mover's moves from a state come in the moves' own order")
    func movesByMover() {
        let standard = ListingLifecycle.standard
        #expect(standard.moves(from: .live, by: .owner) == [.edit, .pause, .close])
        #expect(standard.moves(from: .live, by: .moderator) == [.remove])
        #expect(standard.moves(from: .live, by: .time) == [.expire])
        #expect(standard.moves(from: .rejected, by: .owner) == [.submit, .edit, .appeal])
        #expect(standard.moves(from: .inReview, by: .moderator) == [.approve, .reject])
        #expect(standard.moves(from: .removed, by: .owner) == [.appeal])
        #expect(standard.moves(from: .closed, by: .owner) == [])
    }

    @Test("An app adds a move the standard table doesn't have, such as relisting a closed listing")
    func adding() {
        let relisting = ListingLifecycle.standard.adding([
            .init(.closed, .renew, .inReview), .init(.closed, .renew, .live)
        ])
        #expect(relisting.moves(from: .closed, by: .owner) == [.renew])
        #expect(relisting.states(after: .renew, from: .closed) == [.inReview, .live])
        #expect(ListingLifecycle.standard.moves(from: .closed, by: .owner) == [])
    }

    @Test("An app takes a move out of the table, such as paused listings expiring")
    func removing() {
        let lifecycle = ListingLifecycle.standard.removing([.init(.paused, .expire, .expired)])
        #expect(lifecycle.allows(.expire, from: .paused) == false)
        #expect(lifecycle.moves(from: .paused, by: .time) == [])
        #expect(lifecycle.allows(.expire, from: .live))
    }

    @Test("The owner is offered the owner's moves from the listing's state at the moment")
    func ownerMoves() {
        let standard = ListingLifecycle.standard
        #expect(standard.ownerMoves(for: Samples.bicycle(), at: Samples.now) == [.edit, .pause, .close])
        #expect(standard.ownerMoves(for: Samples.bicycle(state: .paused), at: Samples.now) == [.edit, .resume, .close])
        // Past its expiration date, a live listing is expired, so it may be renewed.
        let lapsed = Samples.bicycle(expirationDate: Samples.day(-1))
        #expect(standard.ownerMoves(for: lapsed, at: Samples.now) == [.edit, .renew])
    }

    @Test("Appeal is offered only while the decision's appeal is open and its time hasn't ended")
    func appealOnlyWhileOpen() {
        let standard = ListingLifecycle.standard
        func removed(_ appeal: ModerationDecision.Appeal?) -> Listing {
            let decision = ModerationDecision(outcome: .removed, decisionDate: Samples.day(-1), appeal: appeal)
            return Samples.bicycle(state: .removed, moderation: ListingModeration(decision: decision))
        }
        func ownerMoves(appeal: ModerationDecision.Appeal?) -> [Listing.Move] {
            standard.ownerMoves(for: removed(appeal), at: Samples.now)
        }
        #expect(ownerMoves(appeal: .init(deadlineDate: Samples.day(5), state: .open)) == [.appeal])
        #expect(ownerMoves(appeal: .init(deadlineDate: nil, state: .open)) == [.appeal])
        #expect(ownerMoves(appeal: .init(deadlineDate: Samples.now, state: .open)) == [])
        #expect(ownerMoves(appeal: .init(deadlineDate: Samples.day(5), state: .pending)) == [])
        #expect(ownerMoves(appeal: nil) == [])
        let rejection = ModerationDecision(outcome: .rejected, decisionDate: Samples.day(-1))
        let rejected = Samples.bicycle(state: .rejected, moderation: ListingModeration(decision: rejection))
        #expect(standard.ownerMoves(for: rejected, at: Samples.now) == [.submit, .edit])
    }

    @Test("A listing may be deleted in the states the lifecycle allows, by default in every state")
    func deleting() {
        for state in State.allCases {
            #expect(ListingLifecycle.standard.canDelete(Samples.bicycle(state: state), at: Samples.now), "\(state)")
        }
        let keepsLive = ListingLifecycle(ListingLifecycle.standard.transitions, deletableStates: [.draft, .closed])
        #expect(keepsLive.canDelete(Samples.bicycle(state: .closed), at: Samples.now))
        #expect(keepsLive.canDelete(Samples.bicycle(state: .live), at: Samples.now) == false)
        // A live listing past its expiration date is expired, whose deletion the lifecycle decides.
        let onlyExpired = ListingLifecycle(ListingLifecycle.standard.transitions, deletableStates: [.expired])
        #expect(onlyExpired.canDelete(Samples.bicycle(expirationDate: Samples.day(-1)), at: Samples.now))
    }
}
