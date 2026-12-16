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

/// Where things stand between the person viewing and the person whose profile it is: the request between them, what
/// it lets through of the photos, family details and horoscope each asked for on their own, the month's contact
/// views, whether the profile is saved, and whether it was blocked or hidden. A value the page keeps; every change a
/// person makes goes through it.
struct ProfileConnection: Equatable {
    /// How long a request waits for an answer before it runs out: six days.
    static let requestLifetime: TimeInterval = 6 * 86_400

    /// The person whose profile it is.
    let person: SampleProfile
    /// Where the request between them stands.
    private(set) var status = RequestStatus.notSent
    /// When a request that waits for an answer runs out; nil where none waits.
    private(set) var expiresAt: Date?
    /// Where the person's concealed photos stand.
    private(set) var photoAccess = GateState.locked
    /// Where their family's concealed details stand.
    private(set) var detailsAccess = GateState.locked
    /// Where their horoscope's concealed details stand.
    private(set) var horoscopeAccess = GateState.locked
    /// The contact views the person viewing has left this month.
    private(set) var contactViews: Quota
    /// Whether the profile was blocked or hidden; nil while it shows.
    private(set) var removal: ProfileRemoval?
    /// Whether the profile is saved to come back to.
    var isSaved = false
    /// The photo in view, by its place in the gallery.
    var photo = 0
    private var isContactShown = false
    private var loadPhase = ContentPhase.loaded
    private let now: Date

    /// Where things stand in `state`, with `person`, at `now`.
    init(_ state: ProfileDetailState, person: SampleProfile = SamplePeople.featured, now: Date) {
        self.person = person
        self.now = now
        let renewal = now.addingTimeInterval(9 * 86_400)
        let total = SamplePeople.contactViewsPerMonth
        contactViews = .limited(remaining: state == .noContactViews ? 0 : 18, total: total, renewalDate: renewal)
        switch state {
        case .notSent:
            break
        case .sent:
            perform(.send)
            photoAccess = .requested
        case .received:
            status = .received
            expiresAt = now.addingTimeInterval(Self.requestLifetime - 86_400)
        case .accepted, .noContactViews:
            connect()
        case .declined:
            status = .declined
        case .expired:
            status = .expired
        case .blocked:
            removal = .blocked
        case .failed:
            loadPhase = .failed
        case .loading:
            loadPhase = .loading
        }
    }

    /// What the page shows: the profile, its empty state once blocked or hidden, or the load's phase.
    var phase: ContentPhase {
        guard case .loaded = loadPhase, removal != nil else { return loadPhase }
        return .empty
    }

    /// Where the person's contact details stand.
    var contactAccess: ContactAccess {
        guard status == .accepted else { return .afterAcceptance }
        if isContactShown {
            return .shown
        }
        return contactViews.isExhausted ? .exhausted : .viewable
    }

    /// Performs `action` on the request, where it applies to the request as it stands.
    mutating func perform(_ action: RequestAction) {
        guard action.applies(to: status) else { return }
        switch action {
        case .send:
            status = .sent
            expiresAt = now.addingTimeInterval(Self.requestLifetime)
        case .accept:
            connect()
        case .decline:
            status = .declined
            expiresAt = nil
        case .withdraw:
            status = .notSent
            expiresAt = nil
        case .remind:
            break
        }
    }

    /// Asks to see the person's concealed photos.
    mutating func requestPhotos() {
        if photoAccess == .locked {
            photoAccess = .requested
        }
    }

    /// Asks for the family's concealed details.
    mutating func requestDetails() {
        if detailsAccess == .locked {
            detailsAccess = .requested
        }
    }

    /// Asks for the horoscope's concealed details.
    mutating func requestHoroscope() {
        if horoscopeAccess == .locked {
            horoscopeAccess = .requested
        }
    }

    /// Shows the person's contact details for one of the month's views, once connected and while one is left.
    mutating func viewContact() {
        guard contactAccess == .viewable else { return }
        if case .limited(let remaining, let total, let renewalDate) = contactViews {
            contactViews = .limited(remaining: remaining - 1, total: total, renewalDate: renewalDate)
        }
        isContactShown = true
    }

    /// Blocks the person.
    mutating func block() {
        removal = .blocked
    }

    /// Hides the person's profile from the person viewing's matches and searches.
    mutating func hide() {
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

    /// Connects the two: the request accepted, and the photos and details it lets through shown.
    private mutating func connect() {
        status = .accepted
        expiresAt = nil
        photoAccess = .unlocked
        detailsAccess = .unlocked
        horoscopeAccess = .unlocked
    }
}
