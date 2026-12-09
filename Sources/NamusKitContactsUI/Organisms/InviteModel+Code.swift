import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity

extension InviteModel {
    /// Shows a code for someone standing there to scan: an invite that lasts the ``policy``'s code lifetime, and a
    /// new one each time it expires, until ``stopShowingCode()``. While it shows, a request that comes with one of
    /// its codes is accepted at once if the ``policy`` says so, and the code is used up: a new one takes its place.
    ///
    /// Returns once the first code shows. Calling it while a code shows does nothing.
    public func startShowingCode() async {
        guard !isShowingCode else {
            log.debug("Showing a code already")
            return
        }
        isShowingCode = true
        runID += 1
        let run = runID
        log.notice("Started showing an invite code")
        do {
            try showNewCode()
        } catch {
            isShowingCode = false
            return
        }
        guard policy.acceptsRequestsFromShownCode else { return }
        do {
            try await feed.start(contacts) { [weak self] snapshot in
                self?.acceptRequests(withCodesIn: snapshot)
            }
        } catch {
            log.warning("Requests with the code will wait for an answer: the contacts couldn't be read")
        }
        if run != runID {
            feed.stop()
        }
    }

    /// Puts the code away: it no longer shows, and requests that come with it wait for the person's answer. A code
    /// that was scanned keeps working until it expires.
    public func stopShowingCode() {
        guard isShowingCode else { return }
        isShowingCode = false
        runID += 1
        codeTask?.cancel()
        codeTask = nil
        feed.stop()
        unusedCodes.removeAll()
        code = .notMade
        log.notice("Stopped showing the invite code")
    }

    /// Shows a new code in place of the one before, and waits for it to expire.
    func showNewCode() throws(PeopleError) {
        let made = try makeInvite(lasting: policy.codeLifetime)
        code = .ready(made)
        unusedCodes.insert(made.id)
        codeTask?.cancel()
        let run = runID
        codeTask = expiryWait(for: made) { [weak self] in
            self?.codeExpired(made, run: run)
        }
        log.debug("Showing the invite code \(redacted: made.id), which lasts \(policy.codeLifetime)")
    }

    /// Shows a new code once `expired`, the one showing, has expired.
    private func codeExpired(_ expired: InviteLink, run: Int) {
        guard run == runID, code.link == expired else { return }
        log.debug("The invite code \(redacted: expired.id) expired: showing a new one")
        do {
            try showNewCode()
        } catch {
            code = code.updated(at: now())
        }
    }

    /// Accepts each request in `snapshot` that came with a code shown and not used yet.
    ///
    /// The store keeps a request's invite only if it was unexpired when the request arrived, so a request with a code
    /// that has expired since is accepted too.
    func acceptRequests(withCodesIn snapshot: ContactStore.Snapshot) {
        let run = runID
        for request in snapshot.requests where request.direction == .incoming {
            guard let inviteID = request.invite?.id, unusedCodes.remove(inviteID) != nil else { continue }
            log.info("A request came with the code \(redacted: inviteID): accepting \(redacted: request.id)")
            Task { [weak self] in
                await self?.accept(request, withCode: inviteID, run: run)
            }
        }
    }

    /// Accepts `request`, which came with the code `codeID`, hands the acceptance over, shows a new code if that one is
    /// on the screen, and then shows who it added.
    private func accept(_ request: ContactRequest, withCode codeID: UUID, run: Int) async {
        let accepted: (contact: Contact, reply: ContactMessage)
        do {
            accepted = try await contacts.acceptRequest(from: request.id)
        } catch {
            _ = log.failure(of: .accept, on: request.id, error)
            return
        }
        log.info("Added \(redacted: request.id), who scanned the code")
        try? await handoff.deliver(accepted.reply, after: .accept)
        if run == runID, isShowingCode, code.link?.id == codeID {
            try? showNewCode()
        }
        recentlyAdded = PersonSummary(accepted.contact, image: image(accepted.contact.id))
    }
}
