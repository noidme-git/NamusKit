import Foundation
import NamusKitIdentity

extension ContactStore {
    /// How many requests and blocked identities a store keeps, and how long requests last.
    public struct Limits: Sendable, Hashable {
        /// The most requests from others kept waiting for your answer: when another arrives, the oldest goes. 100 by
        /// default.
        public var maximumIncomingRequests: Int

        /// How long requests last. A pending request goes once it's waited this long, and a message dated longer ago
        /// than this, by its sender's clock, is ignored. 30 days by default.
        public var requestLifetime: Duration

        /// The most identities a store blocks. Blocking another throws ``ContactsError/blockListFull`` rather than
        /// quietly unblocking someone. 1,000 by default.
        public var maximumBlockedIDs: Int

        /// Creates limits.
        public init(
            maximumIncomingRequests: Int = 100,
            requestLifetime: Duration = .seconds(30 * 24 * 60 * 60),
            maximumBlockedIDs: Int = 1_000
        ) {
            self.maximumIncomingRequests = maximumIncomingRequests
            self.requestLifetime = requestLifetime
            self.maximumBlockedIDs = maximumBlockedIDs
        }
    }

    /// Everything a store holds at one moment.
    public struct Snapshot: Sendable, Hashable {
        /// The contacts, in the order they were added.
        public let contacts: [Contact]

        /// The pending requests, newest first: at most one with each person.
        public let requests: [ContactRequest]

        /// The blocked IDs, in the order they were blocked.
        public let blockedIDs: [Fingerprint]

        /// Creates a snapshot, for example for a preview.
        public init(contacts: [Contact] = [], requests: [ContactRequest] = [], blockedIDs: [Fingerprint] = []) {
            self.contacts = contacts
            self.requests = requests
            self.blockedIDs = blockedIDs
        }
    }

    /// What a received message changed, and the reply to deliver, when there is one.
    public enum ReceiveResult: Sendable, Hashable {
        /// Someone asked to become your contact. Their request waits for you to accept, decline or block it, and took
        /// the place of any request they'd sent before.
        case requestReceived(ContactRequest)

        /// Someone became your contact: they accepted your request, or asked you while you were asking them. Deliver
        /// `reply` when there's one: your acceptance, in case your own request didn't reach them.
        case contactAdded(Contact, reply: ContactMessage?)

        /// One of your contacts asked again, so they've lost your acceptance or removed you. Deliver `reply`, your
        /// acceptance, to answer them. Their profile is updated.
        case contactAskedAgain(Contact, reply: ContactMessage)

        /// Nothing waits for your answer, for `reason`. An acceptance from a contact still updates their profile.
        case ignored(IgnoreReason)
    }

    /// Why a received message changed nothing that waits for your answer.
    public enum IgnoreReason: Sendable, Hashable {
        /// It's a copy of a message already handled, a request older than the one its sender has waiting, or an
        /// acceptance from someone who's a contact already.
        case duplicate

        /// It's from someone you blocked.
        case blocked

        /// It's dated longer ago than the request lifetime.
        case expired
    }
}
