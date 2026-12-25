import Foundation
import NamusKitCore
import NamusKitPlaces

// Changing: posting, editing, the owner's moves and deleting.
extension AreaListingService {
    /// Publishes a new live listing at the address its change's key makes, filed at its place, until
    /// ``Policy/lifetime`` from now; in review when the area holds it for review. The same change sent again,
    /// even after a relaunch, publishes at the same address.
    ///
    /// - Throws: ``ListingsError/invalid(_:)`` for a category the catalogue doesn't hold or a content with no
    ///   coordinate, and as the area answers.
    public func create(
        in category: ListingCategory.ID,
        _ content: ListingContent,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        let date = now()
        let postKey = Self.postKey(for: key)
        let listing = Listing(
            id: Self.identifier(postKey.rawValue),
            owner: owner,
            categoryID: category,
            content: content,
            state: .live,
            postedDate: date,
            modificationDate: date,
            expirationDate: date.addingTimeInterval(policy.lifetime.timeInterval)
        )
        let created = try await publish(listing, at: postKey, replacing: nil, for: Change(key: key, wipes: wipeCount))
        log.info("Posted the listing \(redacted: created.id), \(public: created.state.rawValue)")
        return created
    }

    /// Publishes the listing with its new content, in the state it's in, keeping the date it was first posted and
    /// its expiry; one paused, expired or rejected changes only here until it's resumed, renewed or submitted again.
    /// The newest edit wins: an edit made against an older revision isn't refused.
    ///
    /// The photos the edit drops come off the photo host, as ``delete(_:key:)`` takes a listing's, once the area may
    /// serve no version that shows them: at once when the area takes the edit, or serves no version of the listing,
    /// as while it's paused. While the area holds the edit for review, or still serves a listing the marketplace
    /// rejected, the version it serves still shows them, so they stay until a later change leaves it serving none,
    /// or the listing is deleted.
    ///
    /// - Throws: ``ListingsError/notFound`` for a listing the area doesn't serve and this device didn't post,
    ///   ``ListingsError/notAllowed`` for someone else's or one its state doesn't let its owner edit,
    ///   ``ListingsError/invalid(_:)`` as for ``create(in:_:key:)``, and as the area answers.
    public func update(
        _ id: Listing.ID,
        in category: ListingCategory.ID,
        to content: ListingContent,
        baseRevision: String?,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        if let kept = keptEntry(for: id), kept.lastWrite == key {
            return kept.listing
        }
        let change = Change(key: key, wipes: wipeCount)
        let entry = try await current(id)
        let date = now()
        let state = await standing(of: entry.listing, at: date)
        guard ListingLifecycle.standard.allows(.edit, from: state) else { throw .notAllowed }
        var listing = entry.listing
        listing.categoryID = category
        listing.content = content
        listing.modificationDate = date
        let edited: Listing
        if state == .live || state == .inReview {
            edited = try await publish(listing, at: entry.postKey, replacing: entry, for: change)
        } else {
            _ = try draft(of: listing, at: entry.postKey)
            let isOlderServed = entry.mayServeAVersion(at: date)
            await keep(listing, at: entry.key, replacing: entry, whileOlderIsServed: isOlderServed, for: change)
            edited = listing
        }
        log.info("Edited the listing \(redacted: id), \(public: edited.state.rawValue)")
        return edited
    }

    /// Makes the owner's move: pausing withdraws the post, and the journal keeps the listing; resuming publishes it
    /// again, unless it expired meanwhile, when it's expired; closing with a deal publishes it as sold for
    /// ``Policy/soldLifetime``, telling no one who it went to, and closing without one withdraws it; renewing, or
    /// submitting a rejected listing again, publishes it for another ``Policy/lifetime``. The date it was first posted
    /// stays.
    ///
    /// A withdrawal the area makes while copies of the post elsewhere, such as a mirror's, may take it only later
    /// stands at once: the journal keeps the listing as the move left it, and the move fails as
    /// ``ListingsError/serverUnavailable``. Sent again with its key, whatever changes came since, the move sends the
    /// withdrawal on to them, and once they all have it, answers the listing as the journal keeps it.
    ///
    /// - Throws: ``ListingsError/unsupported`` for an appeal, which goes to the marketplace's moderators;
    ///   ``ListingsError/notAllowed`` for the moderators' and time's moves, an edit, someone else's listing, or a move
    ///   its state doesn't allow; ``ListingsError/notFound`` for a listing the area doesn't serve and this device
    ///   didn't post; ``ListingsError/serverUnavailable`` while copies of the post elsewhere may still take its
    ///   withdrawal; and as the area answers.
    public func apply(
        _ move: Listing.Move,
        to id: Listing.ID,
        closing: Listing.Closing?,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        switch move {
        case .appeal: throw .unsupported
        case .edit, .approve, .reject, .remove, .reinstate, .expire: throw .notAllowed
        case .submit, .pause, .resume, .close, .renew: break
        }
        if let kept = keptEntry(for: id) {
            if kept.withdrawalsUnderWay.contains(key) {
                return try await finishWithdrawal(of: id, for: key)
            }
            if kept.lastWrite == key {
                return kept.listing
            }
        }
        let change = Change(key: key, wipes: wipeCount)
        let entry = try await current(id)
        let date = now()
        let state = await standing(of: entry.listing, at: date)
        if move == .resume, state == .expired {
            var expired = entry.listing
            expired.state = .expired
            log.info("Didn't resume the listing \(redacted: id), which expired while it was paused")
            return expired
        }
        guard ListingLifecycle.standard.allows(move, from: state) else { throw .notAllowed }
        let moved = try await make(move, closing: closing, at: date, on: entry, for: change)
        log.info("Made the move \(public: move.rawValue) on \(redacted: id): \(public: moved.state.rawValue)")
        return moved
    }

    /// Withdraws the listing's post, forgets the listing here, and then takes its photos off the photo host, those
    /// uploaded here, with those an older version still showed; one the host doesn't take down waits in the journal.
    /// Deleting a listing that's gone already changes nothing.
    ///
    /// A withdrawal the area makes while copies of the post elsewhere, such as a mirror's, may take it only later
    /// stands at once, as the area serves the listing no more: it's forgotten and its photos come off the host all
    /// the same, and the delete fails as ``ListingsError/serverUnavailable``. Sent again with its key, it sends the
    /// withdrawal on to them.
    ///
    /// - Throws: ``ListingsError/notAllowed`` for someone else's listing, ``ListingsError/serverUnavailable`` while
    ///   copies of the post elsewhere may still take its withdrawal, and as the area answers.
    public func delete(_ id: Listing.ID, key: ListingWrite.ID) async throws(ListingsError) {
        let served = try await asking("read a listing") { () async throws(AreaPostError) in
            try await area.posts([.address(Self.address(of: id))])
        }
        guard served.allSatisfy({ $0.author == owner }) else { throw .notAllowed }
        let isEverywhere = try await withdrawPost(of: id, key: key)
        let kept = keptEntry(for: id)?.photosShown ?? []
        let shown = kept.union(served.flatMap { post in post.body.content.photos.map(\.id) })
        forget(id)
        log.info("Deleted the listing \(redacted: id)")
        await takeDown(shown)
        guard isEverywhere else { throw .serverUnavailable }
    }

    // MARK: Publishing

    /// Publishes `listing` at `postKey` once for `change`, keeps it in the journal in place of `previous`, and returns
    /// it as the area now holds it: live, closed when sold, or in review when the area holds it for review; with what
    /// only this device knows of it, who a sold thing went to and its exact place. Once the area takes it, the photos
    /// only older versions showed come off the photo host; while the area holds it for review, they stay.
    func publish(
        _ listing: Listing,
        at postKey: AreaPost<Listing>.Key,
        replacing previous: JournalEntry?,
        for change: Change
    ) async throws(ListingsError) -> Listing {
        let draft = try draft(of: listing, at: postKey)
        let publication = try await asking("publish") { () async throws(AreaPostError) in
            try await area.publish(draft, key: Self.writeKey(for: change.key))
        }
        let post: AreaPost<Listing>
        let isHeld: Bool
        switch publication {
        case .posted(let posted): (post, isHeld) = (posted, false)
        case .held(let held): (post, isHeld) = (held, true)
        }
        guard var published = self.listing(from: post) else {
            log.warning("The area answered a publish with a post that isn't replaceable")
            throw .malformed
        }
        if isHeld, published.state == .live {
            published.state = .inReview
        }
        published.closing = listing.closing
        published.content.locality = listing.content.locality
        await keep(published, at: postKey.rawValue, replacing: previous, whileOlderIsServed: isHeld, for: change)
        return published
    }

    /// Keeps `listing` in the journal at `key` as `change` left it, in place of `previous`, with the withdrawals under
    /// way `previous` keeps, and takes off the photo host the photos only older versions showed, those `previous`
    /// showed and `listing` doesn't. While the area may still serve an older version (`whileOlderIsServed`), they stay
    /// on the host instead, kept with the entry until a later change leaves the area serving no older version, or the
    /// listing is deleted.
    private func keep(
        _ listing: Listing,
        at key: String,
        replacing previous: JournalEntry?,
        whileOlderIsServed isOlderServed: Bool,
        for change: Change
    ) async {
        let older = (previous?.photosShown ?? []).subtracting(listing.content.photos.map(\.id))
        let entry = JournalEntry(
            key: key,
            listing: listing,
            lastWrite: change.key,
            photosOfOlderVersions: isOlderServed ? older : [],
            withdrawalsUnderWay: previous?.withdrawalsUnderWay ?? []
        )
        keep(entry, for: change)
        if !isOlderServed {
            await takeDown(older)
        } else if !older.isEmpty {
            log.debug("Kept \(older.count) photos on the host, which an older version the area may serve shows")
        }
    }

    /// The post that publishes `listing` at `postKey`: filed in its place's cells from length 3 to 6, its topics its
    /// category and those above it, its labels its price's bands, until its expiry. Its body names the listing by the
    /// post's key, places it at the centre of its finest cell, so its exact place stays on the device, and leaves out
    /// what the marketplace says rather than its owner, and who a sold thing went to.
    ///
    /// - Throws: ``ListingsError/invalid(_:)`` for a category the catalogue doesn't hold or can't file, or a
    ///   listing with no coordinate.
    func draft(
        of listing: Listing,
        at postKey: AreaPost<Listing>.Key
    ) throws(ListingsError) -> AreaPost<Listing>.Draft {
        guard let topics = indexing.topics(for: listing.categoryID, in: tree) else {
            throw .invalid([ListingProblem(.category, .notAnOption)])
        }
        guard let coordinate = listing.content.locality?.coordinate else {
            throw .invalid([ListingProblem(.locality, .missing)])
        }
        let scope = AreaScope(coordinate, lengths: ListingIndexing.cellLengths)
        var content = listing.content
        content.locality?.coordinate = scope.center
        let body = Listing(
            id: Self.identifier(postKey.rawValue),
            owner: listing.owner,
            categoryID: listing.categoryID,
            content: content,
            state: listing.state == .closed ? .closed : .live,
            postedDate: listing.postedDate,
            modificationDate: listing.modificationDate,
            expirationDate: listing.expirationDate,
            closing: listing.closing.map { Listing.Closing(outcome: $0.outcome, closedDate: $0.closedDate) }
        )
        return AreaPost.Draft(
            body: body,
            scope: scope,
            persistence: .replaceable(postKey),
            topics: Set(topics),
            labels: Set(indexing.labels(for: listing.content.pricing)),
            expirationDate: listing.expirationDate
        )
    }

    /// The owner's listing `id` as it stands: the area's version when it serves one, reconciled with the journal's,
    /// and the journal's otherwise.
    ///
    /// - Throws: ``ListingsError/notFound`` when neither has it, ``ListingsError/notAllowed`` when it's someone
    ///   else's, and as the area answers.
    func current(_ id: Listing.ID) async throws(ListingsError) -> JournalEntry {
        let kept = keptEntry(for: id)
        let served = try await asking("read a listing") { () async throws(AreaPostError) in
            try await area.posts([.address(Self.address(of: id))])
        }.first
        switch (kept, served) {
        case (nil, nil):
            throw .notFound
        case (let kept?, nil):
            return kept
        case (let kept, let served?):
            guard served.author == owner else { throw .notAllowed }
            guard let listing = listing(from: served) else { throw .notFound }
            return JournalEntry(
                key: kept?.key ?? served.body.id.rawValue,
                listing: reconciled(listing, with: kept),
                lastWrite: nil,
                photosOfOlderVersions: kept?.photosOfOlderVersions ?? [],
                withdrawalsUnderWay: kept?.withdrawalsUnderWay ?? []
            )
        }
    }

    /// Withdraws the listing's post once for `change`, keeps `listing` in the journal as the change left it, and
    /// returns it. The area serves no version of it any more, so the photos only older versions showed come off the
    /// photo host. While copies of the post elsewhere may take the withdrawal only later, the entry keeps the change
    /// among its withdrawals under way, so the change sent again sends it on to them.
    ///
    /// - Throws: ``ListingsError/serverUnavailable`` once the journal keeps the listing, while copies of the post
    ///   elsewhere may take the withdrawal only later, and as the area answers.
    private func withdraw(
        _ listing: Listing,
        for change: Change,
        from entry: JournalEntry
    ) async throws(ListingsError) -> Listing {
        let isEverywhere = try await withdrawPost(of: listing.id, key: change.key)
        var replaced = entry
        if !isEverywhere {
            replaced.withdrawalsUnderWay.insert(change.key)
        }
        await keep(listing, at: entry.key, replacing: replaced, whileOlderIsServed: false, for: change)
        guard isEverywhere else { throw .serverUnavailable }
        return listing
    }

    /// Withdraws the listing's post once for `key`: true once every copy of it has the withdrawal, and false when the
    /// area serves it no more while copies of it elsewhere, such as a mirror's, may take the withdrawal only later,
    /// when the change is to be sent again.
    ///
    /// - Throws: As the area answers.
    private func withdrawPost(of id: Listing.ID, key: ListingWrite.ID) async throws(ListingsError) -> Bool {
        let isEverywhere = try await asking("withdraw") { () async throws(AreaPostError) -> Bool in
            do throws(AreaPostError) {
                try await area.withdraw([.address(Self.address(of: id))], key: Self.writeKey(for: key))
                return true
            } catch .copiesPending {
                return false
            }
        }
        if !isEverywhere {
            log.notice("The area withdrew the listing \(redacted: id); copies elsewhere may take the withdrawal later")
        }
        return isEverywhere
    }

    /// Sends the withdrawal the change `key` made on to the copies of the post still to take it, and once they all
    /// have it, drops the change from the journal entry's withdrawals under way and returns the listing as the entry
    /// keeps it, with the changes made since.
    ///
    /// - Throws: ``ListingsError/serverUnavailable`` while a copy may still take it later, ``ListingsError/notFound``
    ///   once the listing is forgotten here, and as the area answers.
    private func finishWithdrawal(of id: Listing.ID, for key: ListingWrite.ID) async throws(ListingsError) -> Listing {
        let change = Change(key: key, wipes: wipeCount)
        guard try await withdrawPost(of: id, key: key) else { throw .serverUnavailable }
        guard var entry = keptEntry(for: id) else { throw .notFound }
        entry.withdrawalsUnderWay.remove(key)
        keep(entry, for: change)
        log.info("Every copy of the listing \(redacted: id) has the withdrawal of an earlier move")
        return entry.listing
    }

    /// The state `listing` is in at `date`, with the marketplace's decision on it: rejected or removed when the
    /// decision says so.
    func standing(of listing: Listing, at date: Date) async -> Listing.State {
        await moderated([listing])[0].state(at: date)
    }

    /// Makes `move` at `date` on the listing `entry` keeps, once for `change`, and returns the listing as it leaves
    /// it.
    private func make(
        _ move: Listing.Move,
        closing: Listing.Closing?,
        at date: Date,
        on entry: JournalEntry,
        for change: Change
    ) async throws(ListingsError) -> Listing {
        var listing = entry.listing
        listing.modificationDate = date
        switch move {
        case .pause:
            listing.state = .paused
            return try await withdraw(listing, for: change, from: entry)
        case .close where closing?.outcome == .completed:
            listing.state = .closed
            listing.closing = Listing.Closing(
                outcome: .completed,
                counterparty: closing?.counterparty,
                closedDate: date
            )
            listing.expirationDate = date.addingTimeInterval(policy.soldLifetime.timeInterval)
        case .close:
            listing.state = .closed
            listing.closing = Listing.Closing(outcome: .withdrawn, closedDate: date)
            return try await withdraw(listing, for: change, from: entry)
        case .resume:
            listing.state = .live
        default:
            listing.state = .live
            listing.expirationDate = date.addingTimeInterval(policy.lifetime.timeInterval)
        }
        return try await publish(listing, at: entry.postKey, replacing: entry, for: change)
    }
}
