import Foundation
import NamusKitCore
import NamusKitModeration

/// A marketplace backend that lives in memory, for tests and previews: it answers as a backend would, for one person,
/// records what it was asked, and fails or holds calls as a test scripts them.
///
/// ```swift
/// @Test func aRepeatedCreateMakesOneListing() async throws {
///     let service = InMemoryListingService(account: seller, categories: categories, now: { now })
///     let key = ListingWrite.ID()
///     let first = try await service.create(in: bicycles, content, key: key)
///     #expect(try await service.create(in: bicycles, content, key: key) == first)
///     #expect(await service.listings == [first])
/// }
/// ```
///
/// It behaves like this:
///
/// - **Changes, once each.** It keeps each key's answer and gives it again to a call that repeats the key; a key used
///   again for another call is ``ListingsError/conflict``. A refused change keeps nothing, so it can be tried again.
/// - **Listings.** A listing is created in a category it holds, as the account's, named `listing-1`, `listing-2` and
///   so on, and goes live at once, or into review when it reviews new listings. Edits and the owner's moves follow
///   the lifecycle from the listing's state at its clock's date; a move it doesn't allow, or one on someone else's
///   listing, is ``ListingsError/notAllowed``. Each change gives the listing a new revision, and an edit against
///   another revision than the listing's is ``ListingsError/conflict``. A renewed listing no longer expires.
/// - **Allowances.** Creating uses the allowance an ``AllowanceLedger`` chooses, ending soonest first, and with none
///   left it's ``ListingsError/allowanceNeeded(_:)``. A package for many listings grants allowances, which start when
///   it's redeemed. One for one listing adds its placements to that listing, back to back from then, paid when the
///   package has a price: such a listing shows as sponsored while one is active.
/// - **Offers.** Steps go through the negotiation, whoever takes them: ``send(_:key:)`` as the account, and
///   ``receive(_:from:)`` as the other side.
/// - **Search.** It finds the live listings the query ``ListingQuery/matches(_:in:currencyCode:locale:areaTolerance:)``
///   in its currency, with its categories and words folded in no language, in the order the listings were given and
///   made. Pages hold `pageSize` listings, and a page mark it didn't give is ``ListingsError/notFound``.
/// - **Saved listings.** It keeps them in the order they were saved, each dated by its clock, and keeps one whose
///   listing has gone until it's unsaved; saving a listing it doesn't hold is ``ListingsError/notFound``.
/// - **Photos.** It keeps each photo uploaded until it's deleted; deleting one it doesn't keep is
///   ``ListingsError/notFound``.
///
/// To test a failure, ``setError(_:for:)`` a kind of call; to test what happens while calls are slow, ``hold(_:)`` a
/// kind and ``release(_:)`` it later. As a stand-in for tests and previews it never logs.
public actor InMemoryListingService: ListingService {
    /// Every call made to it, in order, recorded as the call arrives, before it waits or fails.
    public private(set) var requests: [Request] = []
    /// The listings it holds, in the order they were given and made.
    public internal(set) var listings: [Listing]

    /// The person every call is made as.
    let account: PersonID
    let storedCategories: [ListingCategory]
    /// The currency its search compares prices and amounts in.
    let currencyCode: String
    let storedOptions: [ListingAttribute.Key: [ListingAttribute.Option]]
    let storedPackages: [ListingPackage]
    var storedOffers: [ListingOffer]
    var storedSearches: [SavedSearch]
    var storedSavedListings: [SavedListing]
    var storedPhotos: Set<Listing.Photo.ID> = []
    var storedAllowances: [Allowance]
    let lifecycle: ListingLifecycle
    let negotiation: ListingOffer.Negotiation
    let reviewsNewListings: Bool
    let pageSize: Int
    let now: @Sendable () -> Date

    private var errors: [Request.Kind: ListingsError] = [:]
    private var heldKinds: Set<Request.Kind> = []
    private var waitingCalls: [Request.Kind: [Int: CheckedContinuation<Void, Never>]] = [:]
    private var callCount = 0
    private var keptAnswers: [ListingWrite.ID: KeptAnswer] = [:]
    private var madeCount = 0

    /// A change's answer, kept under its key with the call that made it.
    private struct KeptAnswer {
        /// The call that made the change.
        let request: Request
        /// What the call returned.
        let answer: any Sendable
    }

    /// Creates a service.
    ///
    /// - Parameters:
    ///   - account: The person every call is made as.
    ///   - categories: The marketplace's categories, parents before their children.
    ///   - currencyCode: The marketplace's currency, as an ISO 4217 code such as "EUR": its search finds by price
    ///     only listings priced in it. "XXX", ISO 4217's code for no currency, by default, so a search by price finds
    ///     no listing until it's given the currency its listings are priced in.
    ///   - listings: The listings it holds at first.
    ///   - offers: The offers it holds at first.
    ///   - savedSearches: The person's saved searches at first.
    ///   - savedListings: The person's saved listings at first, in the order they were saved.
    ///   - allowances: The person's allowances at first; none, so listings aren't metered, by default.
    ///   - packages: The packages it sells.
    ///   - loadedOptions: The options of attributes whose options load on demand, by attribute, each offered while
    ///     its condition holds.
    ///   - lifecycle: The moves it allows; the standard lifecycle by default.
    ///   - negotiation: Its rules for offers; the standard rules by default.
    ///   - reviewsNewListings: Whether a new listing goes into review rather than live; false by default.
    ///   - pageSize: How many listings or offers a page holds; at least 1, and 20 by default.
    ///   - now: The clock that dates its changes and decides what's live.
    public init(
        account: PersonID,
        categories: [ListingCategory] = [],
        currencyCode: String = "XXX",
        listings: [Listing] = [],
        offers: [ListingOffer] = [],
        savedSearches: [SavedSearch] = [],
        savedListings: [SavedListing] = [],
        allowances: [Allowance] = [],
        packages: [ListingPackage] = [],
        loadedOptions: [ListingAttribute.Key: [ListingAttribute.Option]] = [:],
        lifecycle: ListingLifecycle = .standard,
        negotiation: ListingOffer.Negotiation = .standard,
        reviewsNewListings: Bool = false,
        pageSize: Int = 20,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.account = account
        self.storedCategories = categories
        self.currencyCode = currencyCode
        self.listings = listings
        self.storedOffers = offers
        self.storedSearches = savedSearches
        self.storedSavedListings = savedListings
        self.storedAllowances = allowances
        self.storedPackages = packages
        self.storedOptions = loadedOptions
        self.lifecycle = lifecycle
        self.negotiation = negotiation
        self.reviewsNewListings = reviewsNewListings
        self.pageSize = max(1, pageSize)
        self.now = now
    }

    // MARK: Scripting

    /// Makes every call of `kind` fail with `error` from now on, before it does anything, or work again when `error`
    /// is nil.
    public func setError(_ error: ListingsError?, for kind: Request.Kind) {
        errors[kind] = error
    }

    /// Makes every call of `kind` wait from now on, until ``release(_:)``. A held call is recorded as it arrives, and
    /// works out its answer once released; one whose task is cancelled while it waits fails with
    /// ``ListingsError/networkUnavailable``, as a request a network adapter gives up on does.
    public func hold(_ kind: Request.Kind) {
        heldKinds.insert(kind)
    }

    /// Lets the held calls of `kind` go on, in the order they arrived, and stops holding the calls that follow.
    public func release(_ kind: Request.Kind) {
        heldKinds.remove(kind)
        let waiting = waitingCalls.removeValue(forKey: kind) ?? [:]
        for call in waiting.keys.sorted() {
            waiting[call]?.resume()
        }
    }

    /// Replaces the person's allowances, as the backend would after granting or taking some away.
    public func setAllowances(_ allowances: [Allowance]) {
        storedAllowances = allowances
    }

    /// Makes the moderators' decision about a listing: the move its outcome stands for, through the lifecycle, with
    /// the decision kept on the listing. An amendment, a restriction or a dismissal keeps the listing's state.
    ///
    /// - Throws: ``ListingsError/notFound`` when it holds no such listing, and ``ListingsError/notAllowed`` when the
    ///   lifecycle doesn't allow the move from the listing's state.
    public func decide(_ moderation: ListingModeration, for id: Listing.ID) throws(ListingsError) {
        guard let index = listings.firstIndex(where: { $0.id == id }) else { throw .notFound }
        var listing = listings[index]
        let date = now()
        var state = listing.state(at: date, lifecycle: lifecycle)
        if let move = moderation.decision.outcome.move {
            guard let next = nextState(after: move, from: state) else { throw .notAllowed }
            state = next
        }
        listing.moderation = moderation
        settle(&listing, in: state, at: date)
        listings[index] = listing
    }

    /// Makes the moderators' decision about a listing, with no field at fault and no earlier category: the same as
    /// deciding with a ``ListingModeration`` that holds only `decision`.
    ///
    /// - Throws: As deciding with that ``ListingModeration`` throws.
    @available(*, deprecated, message: "Use decide(_:for:) with a ListingModeration instead.")
    public func decide(_ decision: ModerationDecision, for id: Listing.ID) throws(ListingsError) {
        try decide(ListingModeration(decision: decision), for: id)
    }

    /// Takes a step of an offer as `person`, the other side of it, through the negotiation.
    ///
    /// - Throws: ``ListingsError/notFound`` when it holds no such offer or listing, and the rule the step breaks.
    public func receive(_ step: ListingOffer.Step, from person: PersonID) throws(ListingsError) {
        _ = try taking(step, by: person)
    }

    // MARK: Calls

    /// Records `request`, waits while its kind is held, and throws the error set for its kind.
    func arrive(_ request: Request) async throws(ListingsError) {
        requests.append(request)
        if heldKinds.contains(request.kind) {
            try await waitForRelease(of: request.kind)
        }
        if let error = errors[request.kind] {
            throw error
        }
    }

    /// Answers a change: once it has arrived, the answer kept for its key, or `work`'s answer, kept for its key.
    ///
    /// - Throws: ``ListingsError/conflict`` when the key was used for another call, and `work`'s error, which keeps
    ///   nothing.
    func change<Answer: Sendable>(
        _ request: Request,
        _ work: () throws(ListingsError) -> Answer
    ) async throws(ListingsError) -> Answer {
        try await arrive(request)
        guard let key = request.key else { return try work() }
        if let kept = keptAnswers[key] {
            guard kept.request == request, let answer = kept.answer as? Answer else { throw .conflict }
            return answer
        }
        let answer = try work()
        keptAnswers[key] = KeptAnswer(request: request, answer: answer)
        return answer
    }

    /// Waits until ``release(_:)`` lets calls of `kind` go on.
    ///
    /// - Throws: ``ListingsError/networkUnavailable`` when the task is cancelled first.
    private func waitForRelease(of kind: Request.Kind) async throws(ListingsError) {
        callCount += 1
        let call = callCount
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume()
                } else {
                    waitingCalls[kind, default: [:]][call] = continuation
                }
            }
        } onCancel: {
            Task { await self.stopWaiting(call, of: kind) }
        }
        if Task.isCancelled {
            throw .networkUnavailable
        }
    }

    /// Lets the held call `call` of `kind` go on, if it still waits.
    private func stopWaiting(_ call: Int, of kind: Request.Kind) {
        waitingCalls[kind]?.removeValue(forKey: call)?.resume()
    }

    // MARK: Helpers

    /// The state a listing in `state` goes to after `move`: into review only for a new listing it reviews, or when
    /// review is the only way; nil when the lifecycle doesn't allow the move.
    func nextState(after move: Listing.Move, from state: Listing.State) -> Listing.State? {
        let states = lifecycle.states(after: move, from: state)
        if move == .submit, reviewsNewListings, states.contains(.inReview) {
            return .inReview
        }
        return Listing.State.allCases.first { $0 != .inReview && states.contains($0) }
            ?? (states.contains(.inReview) ? .inReview : nil)
    }

    /// Puts `listing` in `state` at `date`, with a new revision, dating its first post when it goes live.
    func settle(_ listing: inout Listing, in state: Listing.State, at date: Date) {
        listing.state = state
        if state == .live, listing.postedDate == nil {
            listing.postedDate = date
        }
        listing.modificationDate = date
        madeCount += 1
        listing.revision = String(madeCount)
    }

    /// A new identifier, `prefix` and a number it hasn't used.
    func madeID<ID: RawRepresentable<String>>(_ prefix: String) -> ID {
        madeCount += 1
        guard let id = ID(rawValue: "\(prefix)-\(madeCount)") else {
            preconditionFailure("\(ID.self) refuses \(prefix)-\(madeCount), which every identifier limit admits.")
        }
        return id
    }

    /// The position of `id` among the listings, which must be the account's.
    ///
    /// - Throws: ``ListingsError/notFound`` when there's none, and ``ListingsError/notAllowed`` when it's someone
    ///   else's.
    func ownIndex(of id: Listing.ID) throws(ListingsError) -> Int {
        guard let index = listings.firstIndex(where: { $0.id == id }) else { throw .notFound }
        guard listings[index].owner == account else { throw .notAllowed }
        return index
    }

    /// The page of `items` that starts at the mark `page`, and the mark of the next; nil after the last.
    ///
    /// - Throws: ``ListingsError/notFound`` for a mark it didn't give.
    func page<Item>(of items: [Item], at page: String?) throws(ListingsError) -> (items: [Item], next: String?) {
        var start = 0
        if let page {
            guard let offset = Int(page), (0...items.count).contains(offset) else { throw .notFound }
            start = offset
        }
        let end = min(start + pageSize, items.count)
        return (Array(items[start..<end]), end < items.count ? String(end) : nil)
    }

    /// The step of an offer `person` takes, through the negotiation, kept as the offer it leaves.
    func taking(_ step: ListingOffer.Step, by person: PersonID) throws(ListingsError) -> ListingOffer {
        let existing = storedOffers.first { $0.id == step.offerID }
        let listingID: Listing.ID
        switch step {
        case .make(_, let listing, _, _):
            listingID = listing
        case .respond:
            guard let existing else { throw .notFound }
            listingID = existing.listingID
        }
        guard let listing = listings.first(where: { $0.id == listingID }) else { throw .notFound }
        let offer = try negotiation.applying(
            step, by: person, listing: listing, offer: existing, openOffers: storedOffers, at: now()
        )
        if let index = storedOffers.firstIndex(where: { $0.id == offer.id }) {
            storedOffers[index] = offer
        } else {
            storedOffers.append(offer)
        }
        return offer
    }
}

extension ModerationDecision.Outcome {
    /// The moderators' move the outcome stands for; nil for one that moves no listing.
    fileprivate var move: Listing.Move? {
        switch self {
        case .approved: .approve
        case .rejected: .reject
        case .removed: .remove
        case .reinstated: .reinstate
        case .restricted, .amended, .dismissed: nil
        }
    }
}
