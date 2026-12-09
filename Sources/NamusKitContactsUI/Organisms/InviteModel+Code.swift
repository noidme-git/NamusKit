import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity

extension InviteModel {
    /// Shows a code for someone standing there to scan: an invite that lasts the ``policy``'s code lifetime, and a
    /// new one each time it expires, until ``stopShowingCode()``. While it shows, if the ``policy`` says so, a request
    /// that comes with one of its codes is accepted at once, unless its name is like a contact's, and the code is used
    /// up: a new one takes its place.
    ///
    /// Returns once the first code shows. Calling it while a code shows does nothing.
    public func startShowingCode() async {
        guard !isShowingCode else {
            log.debug("Showing a code already")
            return
        }
        isShowingCode = true
        runID += 1
        codeError = nil
        log.notice("Started showing an invite code")
        do {
            try showNewCode()
        } catch {
            isShowingCode = false
            codeError = error
            return
        }
        await followRequestsWithCode()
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
        codeError = nil
        log.notice("Stopped showing the invite code")
    }

    /// Follows the store while the code shows and the ``policy`` accepts its requests, so a request with it is
    /// accepted at once. Following already, or with nothing to follow for, it does nothing.
    func followRequestsWithCode() async {
        guard isShowingCode, policy.acceptsRequestsFromShownCode, !feed.isFollowing else { return }
        let run = runID
        do {
            try await feed.start(contacts) { [weak self] snapshot in
                self?.acceptRequests(withCodesIn: snapshot)
            }
        } catch {
            guard run == runID else { return }
            codeError = .storageFailed
            log.warning("Requests with the code will wait for an answer: the contacts couldn't be read")
            return
        }
        guard run == runID, codeError == .storageFailed else { return }
        codeError = nil
    }

    /// Shows a new code in place of the one before, and waits for it to expire.
    func showNewCode() throws(ContactsUIError) {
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

    /// Shows a new code in place of `used`, if `used` still shows for the run `run`.
    private func replaceCode(_ used: UUID, run: Int) {
        guard run == runID, isShowingCode, code.link?.id == used else { return }
        log.debug("The invite code \(redacted: used) is used up: showing a new one")
        showNextCode()
    }

    /// Shows a new code once `expired`, the one showing, has expired, and follows the store again if it couldn't
    /// before.
    private func codeExpired(_ expired: InviteLink, run: Int) {
        guard run == runID, code.link == expired else { return }
        log.debug("The invite code \(redacted: expired.id) expired: showing a new one")
        showNextCode()
        guard policy.acceptsRequestsFromShownCode, !feed.isFollowing else { return }
        Task { [weak self] in
            await self?.followRequestsWithCode()
        }
    }

    /// Shows a new code; if none can be made, shows the one there as it stands and says why.
    private func showNextCode() {
        do {
            try showNewCode()
        } catch {
            codeError = error
            code = code.updated(at: now())
        }
    }

    /// Accepts each request in `snapshot` that came with a code shown and not used yet, unless its name is like a
    /// contact's: that one uses the code up, and waits for the person's answer with its warning.
    ///
    /// The store keeps a request's invite only if it was unexpired when the request arrived, so a request with a code
    /// that has expired since is accepted too.
    func acceptRequests(withCodesIn snapshot: ContactStore.Snapshot) {
        let run = runID
        var lookalikes: LookalikeCheck?
        for request in snapshot.requests where request.direction == .incoming {
            guard let codeID = request.invite?.id, unusedCodes.remove(codeID) != nil else { continue }
            let check = lookalikes ?? LookalikeCheck(contacts: snapshot.contacts)
            lookalikes = check
            guard check.notice(for: request.profile.name, from: request.id) == nil else {
                log.warning("""
                    A request with the code \(redacted: codeID) looks like a contact: left waiting, from \
                    \(redacted: request.id)
                    """)
                replaceCode(codeID, run: run)
                continue
            }
            log.info("A request came with the code \(redacted: codeID): accepting \(redacted: request.id)")
            Task { [weak self] in
                await self?.accept(request, withCode: codeID, run: run)
            }
        }
    }

    /// Accepts `request`, which came with the code `codeID`, shows a new code if that one is on the screen, shows who
    /// it added, and hands the acceptance over.
    private func accept(_ request: ContactRequest, withCode codeID: UUID, run: Int) async {
        let contact: Contact
        let reply: ContactMessage
        do {
            (contact, reply) = try await contacts.acceptRequest(from: request.id)
        } catch {
            _ = log.failure(of: .acceptRequest, on: request.id, error)
            return
        }
        log.info("Added \(redacted: request.id), who scanned the code")
        replaceCode(codeID, run: run)
        recentlyAdded = PersonSummary(contact, image: image(contact.id))
        do {
            try await handoff.deliver(reply, after: .acceptRequest)
        } catch {
            guard run == runID else { return }
            codeError = error
            return
        }
        guard run == runID, codeError == .deliveryFailed else { return }
        codeError = nil
    }
}
