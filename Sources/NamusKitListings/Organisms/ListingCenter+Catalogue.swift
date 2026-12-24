import Foundation
import NamusKitCore

// What the catalogue offers a draft, what the person's allowances leave, and redeeming a package they bought.
extension ListingCenter {
    // MARK: Options

    /// The options to offer for a choice attribute of a listing in `category`, given the values chosen so far: the
    /// schema's listed options whose condition holds, or, for an attribute whose options load, the backend's for the
    /// values they depend on, kept in memory for the last 50 asked until the catalogue is refreshed.
    ///
    /// - Parameters:
    ///   - key: The attribute.
    ///   - category: The listing's category.
    ///   - chosen: The listing's attribute values so far.
    /// - Throws: ``ListingsError/notFound`` when the catalogue the centre holds has no choice attribute `key` in the
    ///   category, and the backend's error when loaded options can't be read.
    public func options(
        for key: ListingAttribute.Key,
        in category: ListingCategory.ID,
        given chosen: [ListingAttribute.Key: AttributeValue]
    ) async throws(ListingsError) -> [ListingAttribute.Option] {
        guard let attribute = current.categories?[category]?.schema?.attributes.first(where: { $0.key == key }),
              case .choice(let choice) = attribute.kind else { throw .notFound }
        guard case .loaded(let keys) = choice.options else { return attribute.offeredOptions(given: chosen) }
        let question = LoadedOptions.Question(
            category: category, key: key, values: chosen.filter { keys.contains($0.key) }
        )
        if let options = loadedOptions.options(for: question) {
            return options
        }
        let catalogue = partChanges[.categories]
        let wipes = wipeCount
        let options: [ListingAttribute.Option]
        do throws(ListingsError) {
            options = try await service.options(for: key, in: category, given: question.values)
        } catch {
            log.warning("Couldn't load the options of an attribute: \(error)")
            throw error
        }
        if wipeCount == wipes, partChanges[.categories] == catalogue {
            loadedOptions.keep(options, for: question)
        }
        log.debug("Loaded \(options.count) options of an attribute")
        return options
    }

    // MARK: Allowances

    /// What the person would use for `purpose` now, for a listing in `category` in the region `regionCode`: from the
    /// allowances the backend last gave, in the policy's ``Policy/allowanceOrder``, with the uses the listings on
    /// their way, new or renewed, will take already taken off. Once the backend applies one, the centre reads the
    /// allowances again, with the use counted.
    ///
    /// It lets a screen show what's left before the person posts. The backend stays the authority, and refuses a
    /// listing over the limit with ``ListingsError/allowanceNeeded(_:)``.
    ///
    /// - Parameters:
    ///   - purpose: What's metered.
    ///   - category: The listing's category.
    ///   - regionCode: The listing's region, in the backend's codes; nil when it's in none the backend knows.
    public func allowanceChoice(
        for purpose: Allowance.Purpose,
        in category: ListingCategory.ID,
        regionCode: String?
    ) -> AllowanceLedger.Choice {
        let date = now()
        let ledger = AllowanceLedger(current.allowances, order: policy.allowanceOrder)
        return ledger.choice(
            for: purpose,
            categoryPath: categoryPath(to: category),
            regionCode: regionCode,
            at: date,
            holds: listingHolds(in: ledger, at: date)
        )
    }

    // MARK: Packages

    /// Redeems a package the person paid for: the backend grants it once for the order's key, and the allowances it
    /// answers replace those the snapshot holds, at once and for the next launch. A package for one listing shows the
    /// listing's placements at once too, once the listing is read again.
    ///
    /// Call it from the app's handler of the store's transactions, with a key made from the transaction, and finish
    /// the transaction once it returns. When it throws, leave the transaction unfinished: it's handled again later,
    /// and the backend grants it once.
    ///
    /// - Returns: The person's allowances once it's granted.
    /// - Throws: The backend's error, such as ``ListingsError/notFound`` for a package it doesn't sell; nothing is
    ///   kept.
    public func redeem(_ order: PackageOrder) async throws(ListingsError) -> [Allowance] {
        let wipes = wipeCount
        let allowances: [Allowance]
        do throws(ListingsError) {
            allowances = try await service.redeem(order)
        } catch {
            log.warning("Couldn't redeem the package order \(redacted: order.key): \(error)")
            throw error
        }
        guard wipeCount == wipes else {
            log.debug("Kept nothing of a package redeemed before a data wipe")
            return allowances
        }
        current.allowances = allowances
        current.refreshDates[.allowances] = now()
        save(.allowances)
        publish()
        log.info("Redeemed the package order \(redacted: order.key): \(allowances.count) allowances")
        if let listingID = order.listingID {
            _ = try? await listing(listingID)
        }
        return allowances
    }

    // MARK: Reading them again

    /// Reads the allowances again once the backend has applied `request`, when it posted or renewed a listing while
    /// listings are metered: the use it held goes with it, and only the backend knows which allowance it counted.
    func readAllowancesAgain(after request: ListingWrite.Request) {
        guard posting(of: request) != nil, current.allowances.contains(where: { $0.purpose == .listings }) else {
            return
        }
        log.debug("A listing posted or renewed used an allowance: reading the allowances again")
        readAllowancesAgain()
    }

    /// Reads the allowances again from the backend, as the centre's own work, in place of such a read running
    /// before it; a change to them that lands meanwhile, such as a package redeemed, isn't written over.
    func readAllowancesAgain() {
        tasks.run(.allowances, Task { [weak self] in
            _ = await self?.refresh([.allowances])
        })
    }

    // MARK: Helpers

    /// The uses the listings on their way will take, by allowance: each new listing and each renewal takes one of the
    /// allowance `ledger` chooses for it, in the order they were made.
    private func listingHolds(in ledger: AllowanceLedger, at date: Date) -> [Allowance.ID: Int] {
        var holds: [Allowance.ID: Int] = [:]
        for write in current.writes where write.isOnItsWay {
            guard let (category, regionCode) = posting(of: write.request) else { continue }
            let choice = ledger.choice(
                for: .listings, categoryPath: categoryPath(to: category), regionCode: regionCode, at: date, holds: holds
            )
            if case .available(let id, _) = choice {
                holds[id, default: 0] += 1
            }
        }
        return holds
    }

    /// The category and region of the listing `request` posts, new or renewed; nil for any other request.
    private func posting(of request: ListingWrite.Request) -> (ListingCategory.ID, String?)? {
        switch request {
        case .create(_, let category, let content):
            return (category, content.locality?.regionCode)
        case .move(.renew, let id, _):
            guard let listing = current.ownListings.first(where: { $0.id == id }) else { return nil }
            return (listing.categoryID, listing.content.locality?.regionCode)
        default:
            return nil
        }
    }

    /// The categories from the top of the catalogue down to `category`; the category alone when the catalogue the
    /// centre holds doesn't have it.
    private func categoryPath(to category: ListingCategory.ID) -> [ListingCategory.ID] {
        let path = current.categories?.path(to: category).map(\.id) ?? []
        return path.isEmpty ? [category] : path
    }
}

/// The options loaded from the backend lately, the latest asked last, up to ``limit``.
struct LoadedOptions {
    /// What's asked: an attribute's options for a listing in a category, given the values they depend on.
    struct Question: Hashable {
        var category: ListingCategory.ID
        var key: ListingAttribute.Key
        var values: [ListingAttribute.Key: AttributeValue]
    }

    /// How many answers it keeps.
    static let limit = 50

    private var answers: [Question: [ListingAttribute.Option]] = [:]
    /// The questions answered, the latest asked last.
    private var order: [Question] = []

    /// The options kept for `question`, which is now the latest asked; nil when none are kept.
    mutating func options(for question: Question) -> [ListingAttribute.Option]? {
        guard let options = answers[question] else { return nil }
        order.removeAll { $0 == question }
        order.append(question)
        return options
    }

    /// Keeps `options` for `question`, the latest asked, forgetting the answer asked longest ago past the limit.
    mutating func keep(_ options: [ListingAttribute.Option], for question: Question) {
        if answers.updateValue(options, forKey: question) != nil {
            order.removeAll { $0 == question }
        }
        order.append(question)
        while order.count > Self.limit {
            answers[order.removeFirst()] = nil
        }
    }

    /// Forgets every answer.
    mutating func removeAll() {
        answers = [:]
        order = []
    }
}
