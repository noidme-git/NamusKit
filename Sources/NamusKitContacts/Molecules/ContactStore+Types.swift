import Foundation
import NamusKitIdentity

extension ContactStore {
    /// How many requests and blocked identities a store keeps, how long requests last, and how far ahead of this
    /// device's clock a message may be dated.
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

        /// How far ahead of this device's clock a message may be dated, for clocks that are a little wrong. A message
        /// dated further ahead is ignored, so it can't outlast the store's memory of what it already handled. 1 day by
        /// default.
        public var maximumClockSkew: Duration

        /// Creates limits.
        public init(
            maximumIncomingRequests: Int = 100,
            requestLifetime: Duration = .seconds(30 * 24 * 60 * 60),
            maximumBlockedIDs: Int = 1_000,
            maximumClockSkew: Duration = .seconds(24 * 60 * 60)
        ) {
            self.maximumIncomingRequests = maximumIncomingRequests
            self.requestLifetime = requestLifetime
            self.maximumBlockedIDs = maximumBlockedIDs
            self.maximumClockSkew = maximumClockSkew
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

        /// When the first of the pending requests expires; nil when none is pending.
        ///
        /// A request that has expired goes at the store's next call, not on its own, so until then a snapshot can still
        /// show it. To show it gone on time, call the store, for example ``ContactStore/snapshot()``, at this date.
        public let nextExpirationDate: Date?

        /// Creates a snapshot, for example for a preview.
        public init(
            contacts: [Contact] = [],
            requests: [ContactRequest] = [],
            blockedIDs: [Fingerprint] = [],
            nextExpirationDate: Date? = nil
        ) {
            self.contacts = contacts
            self.requests = requests
            self.blockedIDs = blockedIDs
            self.nextExpirationDate = nextExpirationDate
        }
    }

    /// What a received message changed, and the reply to deliver, when there is one.
    public enum ReceivedChange: Sendable, Hashable {
        /// Someone asked to become your contact. Their request waits for you to accept, decline or block it, and took
        /// the place of any request they'd sent before.
        case requestReceived(ContactRequest)

        /// Someone became your contact: they accepted your request, or asked you while you were asking them. Deliver
        /// `reply` when there's one: your acceptance, in case your own request didn't reach them.
        case contactAdded(Contact, reply: ContactMessage?)

        /// One of your contacts asked again, so they've lost your acceptance or removed you. Deliver `reply`, your
        /// acceptance, to answer them. Their profile is updated. A copy sent before the newest message they sent you
        /// is ignored as a duplicate instead.
        case contactAskedAgain(Contact, reply: ContactMessage)

        /// Nothing waits for your answer, for `reason`. An acceptance from a contact still updates their profile, if it
        /// was sent after the profile they have.
        case ignored(IgnoreReason)
    }

    /// Why a received message changed nothing that waits for your answer.
    public enum IgnoreReason: Sendable, Hashable {
        /// It's a copy of a message already handled, a request dated before the newest one handled from its sender, a
        /// copy a contact sent before their newest message, an acceptance from someone who's a contact already, or an
        /// acceptance of a request that was answered before.
        case duplicate

        /// It's from someone you blocked.
        case blocked

        /// It's dated longer ago than the request lifetime.
        case expired

        /// It's dated further ahead of this device's clock than ``Limits/maximumClockSkew``.
        case postdated

        /// It accepts a request you never sent its sender, or sent so long ago that its acceptance would be refused
        /// as expired.
        case unknownRequest
    }
}
