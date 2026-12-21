import Foundation

/// The states the calls list is shown in: every call; only the missed ones; none yet; offline with those it last had;
/// a failed load; and loading.
enum CallsState: PageState {
    case recent
    case missed
    case empty
    case offline
    case failed
    case loading

    static let gallery = CallsState.recent
}

/// Which calls the list shows: all of them, or only those the person missed.
enum CallsFilter: String, CaseIterable, Hashable {
    case all
    case missed

    /// The filter's name, as its segment shows it.
    var title: String {
        PageNames.words(rawValue)
    }
}

/// The person's calls as the calls list keeps them: newest first, filtered to the missed ones or not, and loaded or
/// not. A value the page keeps; each row's summary, and the call a row calls back, are worked out from it.
struct CallHistory: Equatable {
    /// Every call, newest first.
    private let calls: [SampleCall]
    /// Which calls show.
    var filter = CallsFilter.all
    /// Where the load stands, before whether there's anything to show.
    private(set) var loadPhase = ContentPhase.loaded

    /// The calls list in `state`, at `now`.
    init(_ state: CallsState, now: Date) {
        calls = state == .empty ? [] : SampleChats.calls(at: now)
        switch state {
        case .missed: filter = .missed
        case .offline: loadPhase = .offline(lastUpdated: now.addingTimeInterval(-5 * 60))
        case .failed: loadPhase = .failed
        case .loading: loadPhase = .loading
        case .recent, .empty: break
        }
    }

    /// The rows the filter leaves, newest first: who each call was with, as the person sees them, which way it went,
    /// voice or video, how it ended, how many in a row, when, and how long.
    var rows: [CallSummary] {
        calls.filter { filter == .all || $0.outcome == .missed }.map(Self.summary)
    }

    /// What the page shows: the rows, its empty state with none to show, or the load's phase.
    var phase: ContentPhase {
        switch loadPhase {
        case .loaded, .offline: rows.isEmpty ? .empty : loadPhase
        case .loading, .empty, .failed: loadPhase
        }
    }

    /// The call with the identifier `id`, which its row calls back; nil where there's none.
    func call(_ id: String) -> SampleCall? {
        calls.first { $0.id == id }
    }

    /// Loads the calls again after a failure.
    mutating func reload() {
        if loadPhase == .failed {
            loadPhase = .loaded
        }
    }

    /// The row for `call`: a person by their name or number, with their photo; a group by its name.
    private static func summary(of call: SampleCall) -> CallSummary {
        let photo: ImageReference? = if case .person(let contact) = call.subject { contact.photo } else { nil }
        return CallSummary(
            id: call.id,
            name: call.subject.title,
            image: photo,
            colorSeed: call.subject.id,
            direction: call.direction,
            hasVideo: call.hasVideo,
            outcome: call.outcome,
            callCount: call.callCount,
            date: call.date,
            duration: call.duration
        )
    }
}
