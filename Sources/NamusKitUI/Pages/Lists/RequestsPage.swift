import SwiftUI

/// The states the requests page is shown in: requests received, sent and accepted; nothing received; offline with
/// the requests it last had; a failed load; and loading.
enum RequestsState: PageState {
    case received
    case sent
    case accepted
    case empty
    case offline
    case failed
    case loading

    static let gallery = RequestsState.received
}

/// The segments the requests are split into: those received and waiting for an answer, those sent, and those
/// accepted either way.
enum RequestsSegment: String, CaseIterable {
    case received
    case sent
    case accepted

    /// The segment's name.
    var title: String {
        PageNames.words(rawValue)
    }

    /// Whether `request` belongs in the segment: one received while it waits for an answer; one sent while it waits,
    /// and once declined or run out; and one accepted, whoever sent it.
    func holds(_ request: SampleRequest) -> Bool {
        switch self {
        case .received: request.isIncoming && request.status == .received
        case .sent: !request.isIncoming && [.sent, .declined, .expired].contains(request.status)
        case .accepted: request.status == .accepted
        }
    }

    /// What the segment says when it holds nothing.
    var emptyTitle: String {
        switch self {
        case .received: "No requests yet"
        case .sent: "You haven't sent any requests"
        case .accepted: "No connections yet"
        }
    }

    /// Where the segment's requests come from, when it holds nothing.
    var emptyDescription: String {
        switch self {
        case .received: "When someone sends you interest or asks to see more of your profile, it shows here."
        case .sent: "Send interest from a profile you'd like to know more about."
        case .accepted: "Requests you accept, and yours that are accepted, show here."
        }
    }
}

/// The requests between the person using the app and others, as the requests page keeps them: the segment chosen,
/// each request where it stands, and which are new. A value the page keeps; every answer, withdrawal, reminder and
/// open goes through it.
struct RequestsInbox: Equatable {
    /// The segment chosen.
    var segment = RequestsSegment.received
    /// Every request, in no order.
    private(set) var requests: [SampleRequest]
    private var loadPhase = ContentPhase.loaded
    private let now: Date

    /// The requests in `state`, at `now`.
    init(_ state: RequestsState, now: Date) {
        self.now = now
        var requests = SamplePeople.requests(at: now)
        switch state {
        case .received:
            break
        case .sent:
            segment = .sent
        case .accepted:
            segment = .accepted
        case .empty:
            requests.removeAll { RequestsSegment.received.holds($0) }
        case .offline:
            loadPhase = .offline(lastUpdated: now.addingTimeInterval(-15 * 60))
        case .failed:
            loadPhase = .failed
        case .loading:
            loadPhase = .loading
        }
        self.requests = requests
    }

    /// The segment's requests, newest first.
    var shown: [SampleRequest] {
        requests.filter(segment.holds).sorted { $0.date > $1.date }
    }

    /// What the page shows: the segment's requests, its empty state when it holds none, or the load's phase.
    var phase: ContentPhase {
        switch loadPhase {
        case .loaded, .offline: shown.isEmpty ? .empty : loadPhase
        case .loading, .empty, .failed: loadPhase
        }
    }

    /// How many requests received are new.
    var newCount: Int {
        requests.filter { $0.isNew && RequestsSegment.received.holds($0) }.count
    }

    /// Performs `action` on the request with the identifier `id`, where it applies to the request as it stands:
    /// sending one that ran out again starts it now.
    mutating func perform(_ action: RequestAction, on id: String) {
        guard let index = requests.firstIndex(where: { $0.id == id }),
              action.applies(to: requests[index].status) else { return }
        switch action {
        case .send:
            requests[index].status = .sent
            requests[index].date = now
        case .accept:
            requests[index].status = .accepted
            requests[index].isNew = false
        case .decline:
            requests[index].status = .declined
            requests[index].isNew = false
        case .withdraw:
            requests[index].status = .notSent
        case .remind:
            break
        }
    }

    /// Marks the request with the identifier `id` seen, as opening it does.
    mutating func open(_ id: String) {
        guard let index = requests.firstIndex(where: { $0.id == id }) else { return }
        requests[index].isNew = false
    }

    /// The state the profile of the request with the identifier `id` opens in: where the request stands.
    func profileState(of id: String) -> ProfileDetailState {
        switch requests.first(where: { $0.id == id })?.status {
        case .sent: .sent
        case .received: .received
        case .accepted: .accepted
        case .declined: .declined
        case .expired: .expired
        case .notSent, nil: .notSent
        }
    }

    /// Loads the requests again, after a failure.
    mutating func reload() {
        loadPhase = .loaded
    }
}

/// The requests between the person using the app and others, split into Received, Sent and Accepted: each says who
/// it's with, what it asks for, when it came and where it stands, with Accept and Decline beside one received and
/// every action that applies in its swipe and among VoiceOver's actions. A request opens the person's profile.
///
/// It fills the list template with ``RequestRow``s, a segmented `Picker` in the filters' bar, and ``EmptyState``s for
/// an empty segment and for a failure. The interface says "interest", the app's word; the kit's types say "request".
struct RequestsPage: View {
    @State private var inbox: RequestsInbox
    @State private var opened: SampleRequest?

    /// The requests in `state`, at `now`. The state sets the page up once, as it opens; the shell draws a state it
    /// switches to afresh, with `.id(state)`.
    init(state: RequestsState, now: Date = .now) {
        _inbox = State(initialValue: RequestsInbox(state, now: now))
    }

    var body: some View {
        ListTemplate(phase: inbox.phase) {
            ForEach(inbox.shown) { request in
                RequestsRow(request: request) {
                    inbox.open(request.id)
                    opened = request
                } perform: { action in
                    inbox.perform(action, on: request.id)
                }
            }
        } filters: {
            Picker(String("Requests"), selection: $inbox.segment) {
                ForEach(RequestsSegment.allCases, id: \.self) { segment in
                    Text(verbatim: segment.title)
                        .tag(segment)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        } empty: {
            EmptyState(
                Text(verbatim: inbox.segment.emptyTitle),
                systemImage: "envelope.open",
                description: Text(verbatim: inbox.segment.emptyDescription)
            )
        } failure: {
            EmptyState(
                failure: Text(verbatim: "Couldn't load your requests"),
                description: Text(verbatim: "Check your connection, then try again.")
            ) {
                inbox.reload()
            }
        }
        .navigationTitle(Text(verbatim: "Requests"))
        .navigationDestination(item: $opened) { request in
            ProfileDetailPage(state: inbox.profileState(of: request.id), person: request.person)
        }
    }
}

/// One request's row: the person, with their first photo where it may show, what the request asks for in the app's
/// words, when it came and where it stands, with every action that applies.
struct RequestsRow: View {
    /// The request.
    let request: SampleRequest
    /// What opening the row does.
    let open: () -> Void
    /// What an action on the request does.
    let perform: (RequestAction) -> Void

    var body: some View {
        RequestRow(
            request.person.summary(photoAccess: request.status == .accepted ? .unlocked : .locked),
            status: request.status,
            date: request.date,
            detail: Text(verbatim: request.kind.words(received: request.isIncoming)),
            isNew: request.isNew,
            onOpen: open,
            perform: perform
        )
    }
}

#Preview("Requests") {
    PagePreview(.requests) { (state: RequestsState) in
        RequestsPage(state: state)
    }
}
