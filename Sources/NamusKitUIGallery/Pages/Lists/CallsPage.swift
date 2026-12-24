import NamusKitUI
import SwiftUI

/// The person's calls, newest first: who each was with, which way it went, voice or video, how it ended, how many in a
/// row, and when, with All and Missed over them. A row's call button rings who the call was with again, with video
/// where the call had it, and its info button opens their info.
///
/// It fills the list template with ``CallRow``s, a segmented `Picker` in the filters' bar, and ``EmptyState``s for
/// none and for a failure.
struct CallsPage: View {
    @State private var history: CallHistory
    /// The call whose row's call button the person pressed; nil while none.
    @State private var calling: String?
    /// The call whose row's info button the person pressed; nil while none.
    @State private var showingInfo: String?

    /// The calls list in `state`, at `now`. The state sets the page up once, as it opens; the shell draws a state it
    /// switches to afresh, with `.id(state)`.
    init(state: CallsState, now: Date = .now) {
        _history = State(initialValue: CallHistory(state, now: now))
    }

    var body: some View {
        ListTemplate(phase: history.phase) {
            ForEach(history.rows) { row in
                CallRow(row) {
                    calling = row.id
                } onInfo: {
                    showingInfo = row.id
                }
            }
        } filters: {
            Picker(String("Calls"), selection: $history.filter) {
                ForEach(CallsFilter.allCases, id: \.self) { filter in
                    Text(verbatim: filter.title)
                        .tag(filter)
                }
            }
            .pickerStyle(.segmented)
        } empty: {
            if history.filter == .missed {
                EmptyState(
                    Text(verbatim: "No missed calls"),
                    systemImage: "phone",
                    description: Text(verbatim: "Calls you miss show here.")
                )
            } else {
                EmptyState(
                    Text(verbatim: "No calls yet"),
                    systemImage: "phone",
                    description: Text(verbatim: "Call someone from their chat or their info.")
                )
            }
        } failure: {
            EmptyState(
                failure: Text(verbatim: "Couldn't load your calls"),
                description: Text(verbatim: "Check your connection, then try again.")
            ) {
                history.reload()
            }
        }
        .navigationTitle(Text(verbatim: "Calls"))
        .navigationDestination(item: $calling) { id in
            if let call = history.call(id) {
                CallPage(calling: call.subject, hasVideo: call.hasVideo)
            }
        }
        .navigationDestination(item: $showingInfo) { id in
            if let call = history.call(id) {
                InfoPage(subject: call.subject)
            }
        }
    }
}

#Preview("Calls") {
    PagePreview(.calls) { (state: CallsState) in
        CallsPage(state: state)
    }
}
