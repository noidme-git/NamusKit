import NamusKitUI
import SwiftUI

/// The states a person's whole profile is shown in: no request yet, with photos and details held back; interest sent,
/// with photos asked for; interest received; connected, with the month's contact views; connected with none left;
/// declined; run out; blocked; a failed load; and loading.
enum ProfileDetailState: PageState {
    case notSent
    case sent
    case received
    case accepted
    case noContactViews
    case declined
    case expired
    case blocked
    case failed
    case loading

    static let gallery = ProfileDetailState.notSent
}

/// Where a person's contact details stand for the person viewing their profile.
enum ContactAccess: Equatable {
    /// Hidden until the two are connected: one has accepted the other's interest.
    case afterAcceptance
    /// Connected: shown for one of the month's contact views.
    case viewable
    /// Shown: a contact view was spent on them.
    case shown
    /// Connected, with this month's contact views spent.
    case exhausted
}

/// How the person viewing took a profile out of their way.
enum ProfileRemoval: Equatable {
    /// Blocked: neither sees the other.
    case blocked
    /// Hidden from the person viewing's matches and searches.
    case hidden
}

/// What a profile keeps back until the person viewing asks for it and is let see it, each asked for on its own.
enum ProfilePart: CaseIterable, Equatable {
    /// The photos after the first ones they share.
    case photos
    /// Some of their family's details.
    case family
    /// Their time and place of birth.
    case horoscope
}

/// What the person viewing may see of a profile, with the interest between the two where it stands: each part kept
/// back, and the contact details.
struct ProfileAccess: Equatable {
    /// Where the concealed photos stand.
    let photos: GateState
    /// Where the family's concealed details stand.
    let family: GateState
    /// Where the horoscope's concealed details stand.
    let horoscope: GateState
    /// Where the contact details stand.
    let contact: ContactAccess
}

/// Where things stand on a person's profile for the person viewing it, beside the interest between the two, which
/// whoever opened the profile keeps: what the person viewing asked to see, the month's contact views, whether the
/// profile is saved, and whether it was blocked or hidden. A value the profile keeps; every change the person viewing
/// makes goes through it, and it says what the interest lets them see.
///
/// Nothing goes from the profile unless it shows: once it's blocked or hidden, or before it loads, the interest isn't
/// sent or answered, the person isn't blocked or hidden again, and nothing is asked for.
struct ProfileConnection: Equatable {
    /// The person whose profile it is.
    let person: SampleProfile
    /// The contact views the person viewing has left this month.
    private(set) var contactViews: Quota
    /// Whether the profile was blocked or hidden; nil while it shows.
    private(set) var removal: ProfileRemoval?
    /// Whether the profile is saved to come back to.
    var isSaved = false
    /// The photo in view, by its place in the gallery.
    var photo = 0
    private var asked: Set<ProfilePart> = []
    private var isContactShown = false
    private var loadPhase = ContentPhase.loaded
    private let now: Date

    /// Where things stand on the profile of `person` in `state`, at `now`: with photos asked for once interest is
    /// sent, none of the month's contact views left, blocked, a failed load or loading; as it opens otherwise. The
    /// interest between the two is ``SampleRequest/interest(_:with:at:)``'s.
    init(_ state: ProfileDetailState = .notSent, person: SampleProfile = SamplePeople.featured, now: Date) {
        self.person = person
        self.now = now
        let renewal = now.addingTimeInterval(9 * 86_400)
        let total = SamplePeople.contactViewsPerMonth
        contactViews = .limited(remaining: state == .noContactViews ? 0 : 18, total: total, renewalDate: renewal)
        switch state {
        case .sent:
            asked = [.photos]
        case .blocked:
            removal = .blocked
        case .failed:
            loadPhase = .failed
        case .loading:
            loadPhase = .loading
        case .notSent, .received, .accepted, .noContactViews, .declined, .expired:
            break
        }
    }

    /// What the page shows: the profile, its empty state once blocked or hidden, or the load's phase.
    var phase: ContentPhase {
        guard removal != nil, Self.showsContent(loadPhase) else { return loadPhase }
        return .empty
    }

    /// Whether the profile shows, loaded and neither blocked nor hidden: the only time anything goes from it.
    var showsProfile: Bool {
        removal == nil && Self.showsContent(loadPhase)
    }

    /// What the person viewing may see with `interest` where it stands: everything kept back once the two are
    /// connected; until then, each part asked for waiting on its answer, and the rest locked; and the contact details
    /// only once connected, for one of the month's views.
    func access(with interest: SampleRequest) -> ProfileAccess {
        let isConnected = interest.status == .accepted
        func gate(_ part: ProfilePart) -> GateState {
            if isConnected {
                return .unlocked
            }
            return asked.contains(part) ? .requested : .locked
        }
        let contact: ContactAccess = if !isConnected {
            .afterAcceptance
        } else if isContactShown {
            .shown
        } else {
            contactViews.isExhausted ? .exhausted : .viewable
        }
        return ProfileAccess(
            photos: gate(.photos),
            family: gate(.family),
            horoscope: gate(.horoscope),
            contact: contact
        )
    }

    /// Performs `action` on `interest`, the interest between the two, by its own rules: only while the profile shows.
    func perform(_ action: RequestAction, on interest: inout SampleRequest) {
        guard showsProfile else { return }
        interest.perform(action, at: now)
    }

    /// Asks to see `part`, while the profile shows.
    mutating func ask(for part: ProfilePart) {
        guard showsProfile else { return }
        asked.insert(part)
    }

    /// Shows the person's contact details for one of the month's views, while the profile shows, once `interest`
    /// connects the two and while a view is left.
    mutating func viewContact(with interest: SampleRequest) {
        guard showsProfile, access(with: interest).contact == .viewable else { return }
        if case .limited(let remaining, let total, let renewalDate, let endDate) = contactViews {
            contactViews = .limited(remaining: remaining - 1, total: total, renewalDate: renewalDate, endDate: endDate)
        }
        isContactShown = true
    }

    /// Blocks the person, while the profile shows.
    mutating func block() {
        guard showsProfile else { return }
        removal = .blocked
    }

    /// Hides the person's profile from the person viewing's matches and searches, while it shows.
    mutating func hide() {
        guard showsProfile else { return }
        removal = .hidden
    }

    /// Unblocks the person, or shows their profile again.
    mutating func restore() {
        removal = nil
    }

    /// Loads the profile again, after a failure.
    mutating func reload() {
        loadPhase = .loaded
    }

    /// Whether `phase` shows the profile: loaded, or offline with what it last had.
    private static func showsContent(_ phase: ContentPhase) -> Bool {
        switch phase {
        case .loaded, .offline: true
        case .loading, .empty, .failed: false
        }
    }
}
