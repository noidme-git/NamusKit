import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity

extension InviteModel {
    /// The longest text `receive(_:inPerson:)` reads, in bytes of UTF-8: far more than any invite link, and a limit
    /// for whatever else is pasted or scanned.
    static let maximumTextLength = 8_192

    /// Reads someone's invite link, checks it, and shows it as ``received``, in place of any received before.
    ///
    /// - Parameters:
    ///   - url: A link the app was opened with, or one the person pasted.
    ///   - inPerson: Whether the person scanned it from its maker's own screen, in person, which shows the keys are
    ///     theirs: the contact a request makes is verified. False by default.
    /// - Throws: ``ContactsUIError/notAnInvite`` if it isn't one of the app's invite links;
    ///   ``ContactsUIError/malformedInvite`` if it's cut short, changed or not signed by whoever it names;
    ///   ``ContactsUIError/unsupportedVersion`` if a newer version of the app made it;
    ///   ``ContactsUIError/inviteExpired`` once it's expired; ``ContactsUIError/ownIdentity`` for the person's own
    ///   invite; ``ContactsUIError/storageFailed`` if the contacts couldn't be read.
    public func receive(_ url: URL, inPerson: Bool = false) async throws(ContactsUIError) {
        let invite: Invite
        do {
            invite = try format.decode(url, at: now())
        } catch {
            log.warning("Couldn't read an invite: \(error)")
            throw ContactsUIError(error)
        }
        let card = ContactCard(publicIdentity: invite.publicIdentity, profile: invite.profile)
        let person = try await person(for: card, from: "an invite")
        received = ReceivedInvite(invite: invite, person: person, isInPerson: inPerson)
        log.info("""
            Received the invite \(redacted: invite.id) from \(redacted: card.id), in person: \(inPerson), \
            \(public: String(describing: person.relationship)), with a notice: \(person.notice != nil)
            """)
    }

    /// Reads the invite link in `text`, such as a scanned code's or a pasted link's, as `receive(_:inPerson:)` with a
    /// URL does. Spaces and line breaks around the link don't count.
    ///
    /// - Throws: ``ContactsUIError/notAnInvite`` if the text isn't a link, or is longer than any invite link;
    ///   otherwise what `receive(_:inPerson:)` with a URL throws.
    public func receive(_ text: String, inPerson: Bool = false) async throws(ContactsUIError) {
        guard text.utf8.count <= Self.maximumTextLength,
              let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            log.warning("Couldn't read an invite: the text isn't a link")
            throw .notAnInvite
        }
        try await receive(url, inPerson: inPerson)
    }

    /// Takes a contact card someone passed on, and shows it as ``received``, in place of any received before. A card is
    /// the word of whoever passed it on: never in person, and the request it makes is a plain one.
    ///
    /// - Throws: ``ContactsUIError/ownIdentity`` for the person's own card; ``ContactsUIError/storageFailed`` if the
    ///   contacts couldn't be read.
    public func receive(_ card: ContactCard) async throws(ContactsUIError) {
        let person = try await person(for: card, from: "a card")
        received = ReceivedInvite(card: card, person: person)
        log.info("""
            Received a card of \(redacted: card.id), \(public: String(describing: person.relationship)), with a \
            notice: \(person.notice != nil)
            """)
    }

    /// How the screen shows whoever `card` is about, refusing the person's own identity.
    ///
    /// - Parameter kind: What was received, for the log: "an invite" or "a card".
    private func person(for card: ContactCard, from kind: StaticString) async throws(ContactsUIError) -> PersonSummary {
        guard card.id != identity.fingerprint else {
            log.warning("Couldn't take \(public: kind.description): it's the person's own")
            throw .ownIdentity
        }
        let snapshot: ContactStore.Snapshot
        do {
            snapshot = try await contacts.snapshot()
        } catch {
            log.error("Couldn't take \(public: kind.description): the contacts couldn't be read: \(error)")
            throw ContactsUIError(error)
        }
        return person(for: card, in: snapshot)
    }

    /// Asks whoever the ``received`` invite or card is from to become a contact, and hands the request to the app's
    /// delivery. If they had asked the person already, this accepts them instead. ``received`` then shows them as a
    /// request sent, or as a contact.
    ///
    /// A request from an invite carries it, so their app may accept it at once; asked from a code scanned in person,
    /// the contact it makes is verified. Someone who's a contact already isn't asked anything: a code of theirs scanned
    /// in person, still unexpired, marks them verified, as it would a new contact.
    ///
    /// - Throws: ``ContactsUIError/notFound`` if nothing is received; ``ContactsUIError/blocked`` if the person blocked
    ///   them; ``ContactsUIError/inviteExpired`` if a contact's code scanned in person has expired since;
    ///   ``ContactsUIError/deliveryFailed`` if the request couldn't be handed over, when it's saved all the same;
    ///   ``ContactsUIError/storageFailed`` if the store couldn't be read or save.
    public func sendRequest() async throws(ContactsUIError) {
        guard let received else {
            log.warning("Couldn't \(public: PersonAction.sendRequest.rawValue) anyone: nothing is received")
            throw .notFound
        }
        let maker = received.id
        let existing: Contact?
        do {
            existing = try await contacts.load(maker)
        } catch {
            throw log.failure(of: .sendRequest, on: maker, error)
        }
        if let existing {
            try await verify(existing, from: received)
            return
        }
        let message: ContactMessage
        do {
            if let invite = received.invite {
                message = try await contacts.makeRequest(using: invite, inPerson: received.isInPerson)
            } else {
                message = try await contacts.makeRequest(
                    to: received.card.publicIdentity,
                    knownProfile: received.card.profile
                )
            }
        } catch {
            throw log.failure(of: .sendRequest, on: maker, error)
        }
        log.info("""
            Asked \(redacted: maker) with \(public: received.invite == nil ? "a card" : "their invite"), in person: \
            \(received.isInPerson)
            """)
        await refreshReceived()
        try await handoff.deliver(message, after: .sendRequest)
    }

    /// Marks `contact`, whose invite was `received`, verified if the person scanned it from their screen in person and
    /// it hasn't expired since; otherwise asks nothing, since they're a contact already.
    private func verify(_ contact: Contact, from received: ReceivedInvite) async throws(ContactsUIError) {
        guard received.isInPerson, !contact.isVerified, let invite = received.invite else {
            log.debug("Asked nothing: \(redacted: contact.id) is a contact already")
            return
        }
        guard !invite.isExpired(at: now()) else {
            log.warning("""
                Couldn't \(public: PersonAction.markVerified.rawValue) \(redacted: contact.id): their code scanned in \
                person has expired
                """)
            throw .inviteExpired
        }
        do {
            try await contacts.update(contact.id) { $0.isVerified = true }
        } catch {
            throw log.failure(of: .markVerified, on: contact.id, error)
        }
        log.info("Marked \(redacted: contact.id) verified, from their code scanned in person")
        await refreshReceived()
    }

    /// Puts the received invite or card away. Putting none away does nothing.
    public func dismissReceived() {
        guard let received else { return }
        self.received = nil
        log.debug("Put away what was received from \(redacted: received.id)")
    }

    /// Shows whoever the received invite or card is from as the store knows them now.
    private func refreshReceived() async {
        guard let card = received?.card else { return }
        do {
            let snapshot = try await contacts.snapshot()
            guard received?.card == card else { return }
            received?.person = person(for: card, in: snapshot)
        } catch {
            log.error("Couldn't read the contacts again: \(error)")
        }
    }
}
