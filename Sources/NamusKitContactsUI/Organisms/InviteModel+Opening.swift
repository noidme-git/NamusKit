import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity

extension InviteModel {
    /// The longest text `open(_:inPerson:)` reads, in bytes of UTF-8: far more than any invite link, and
    /// a limit for whatever else is pasted or scanned.
    static let maximumTextLength = 8_192

    /// Opens someone's invite link, checks it, and shows it as ``opened``, in place of any opened before.
    ///
    /// - Parameters:
    ///   - url: A link the app was opened with, or one the person pasted.
    ///   - inPerson: Whether the person scanned it from its maker's own screen, in person, which shows the keys are
    ///     theirs: the contact a request makes is verified. False by default.
    /// - Throws: ``PeopleError/notAnInvite`` if it isn't one of the app's invite links; ``PeopleError/damagedInvite``
    ///   if it's cut short, changed or not signed by whoever it names; ``PeopleError/unsupportedVersion`` if a newer
    ///   version of the app made it; ``PeopleError/inviteExpired`` once it's expired; ``PeopleError/ownIdentity`` for
    ///   the person's own invite; ``PeopleError/storageFailed`` if the contacts couldn't be read.
    public func open(_ url: URL, inPerson: Bool = false) async throws(PeopleError) {
        let invite: Invite
        do {
            invite = try format.decode(url, at: now())
        } catch {
            let reason = PeopleError(error)
            log.warning("Couldn't open an invite: \(error)")
            throw reason
        }
        let maker = invite.publicIdentity.fingerprint
        guard maker != identity.fingerprint else {
            log.warning("Couldn't open the invite \(redacted: invite.id): it's the person's own")
            throw .ownIdentity
        }
        let snapshot: ContactStore.Snapshot
        do {
            snapshot = try await contacts.snapshot()
        } catch {
            log.error("Couldn't open the invite \(redacted: invite.id): the contacts couldn't be read: \(error)")
            throw PeopleError(error)
        }
        let person = person(for: invite, in: snapshot)
        opened = OpenedInvite(invite: invite, person: person, isInPerson: inPerson)
        log.info("""
            Opened the invite \(redacted: invite.id) from \(redacted: maker), in person: \(inPerson), \
            \(public: String(describing: person.relationship)), with a notice: \(person.notice != nil)
            """)
    }

    /// Opens the invite link in `text`, such as a scanned code's or a pasted link's, as `open(_:inPerson:)` with a URL
    /// does. Spaces and line breaks around the link don't count.
    ///
    /// - Throws: ``PeopleError/notAnInvite`` if the text isn't a link, or is longer than any invite link; otherwise
    ///   what `open(_:inPerson:)` with a URL throws.
    public func open(_ text: String, inPerson: Bool = false) async throws(PeopleError) {
        guard text.utf8.count <= Self.maximumTextLength,
              let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            log.warning("Couldn't open an invite: the text isn't a link")
            throw .notAnInvite
        }
        try await open(url, inPerson: inPerson)
    }

    /// Asks the maker of the ``opened`` invite to become a contact, and hands the request to the app's delivery. If
    /// they had asked the person already, this accepts them instead. ``opened`` then shows them as a request sent,
    /// or as a contact.
    ///
    /// The request carries their invite, so their app may accept it at once; asked from a code scanned in person, the
    /// contact it makes is verified. Someone who's a contact already isn't asked anything: a code of theirs scanned in
    /// person marks them verified, as it would a new contact.
    ///
    /// - Throws: ``PeopleError/notFound`` if no invite is open; ``PeopleError/blocked`` if the person blocked them;
    ///   ``PeopleError/deliveryFailed`` if the request couldn't be handed over, when it's saved all the same;
    ///   ``PeopleError/storageFailed`` if the store couldn't be read or save.
    public func sendRequest() async throws(PeopleError) {
        guard let opened else {
            log.warning("Couldn't \(public: PersonAction.sendRequest.rawValue) anyone: no invite is open")
            throw .notFound
        }
        let maker = opened.invite.publicIdentity.fingerprint
        let existing: Contact?
        do {
            existing = try await contacts.load(maker)
        } catch {
            throw log.failure(of: .sendRequest, on: maker, error)
        }
        if let existing {
            try await verify(existing, from: opened)
            return
        }
        let message: ContactMessage
        do {
            message = try await contacts.makeRequest(using: opened.invite, inPerson: opened.isInPerson)
        } catch {
            throw log.failure(of: .sendRequest, on: maker, error)
        }
        log.info("Asked \(redacted: maker) with their invite, in person: \(opened.isInPerson)")
        await refreshOpened()
        try await handoff.deliver(message, after: .sendRequest)
    }

    /// Marks `contact`, whose invite is `opened`, verified if the person scanned it from their screen in person;
    /// otherwise asks nothing, since they're a contact already.
    private func verify(_ contact: Contact, from opened: OpenedInvite) async throws(PeopleError) {
        guard opened.isInPerson, !contact.isVerified else {
            log.debug("Asked nothing: \(redacted: contact.id) is a contact already")
            return
        }
        do {
            try await contacts.update(contact.id) { $0.isVerified = true }
        } catch {
            throw log.failure(of: .markVerified, on: contact.id, error)
        }
        log.info("Marked \(redacted: contact.id) verified, from their code scanned in person")
        await refreshOpened()
    }

    /// Puts the opened invite away. Putting none away does nothing.
    public func dismissOpened() {
        guard let opened else { return }
        self.opened = nil
        log.debug("Put away the invite \(redacted: opened.id)")
    }

    /// Shows the opened invite's maker as the store knows them now.
    private func refreshOpened() async {
        guard let invite = opened?.invite else { return }
        do {
            let snapshot = try await contacts.snapshot()
            guard opened?.invite == invite else { return }
            opened?.person = person(for: invite, in: snapshot)
        } catch {
            log.error("Couldn't read the contacts again: \(error)")
        }
    }
}
