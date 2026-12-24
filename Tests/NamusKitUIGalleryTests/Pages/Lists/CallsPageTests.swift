import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// The calls list: the newest first, each with its direction, kind, outcome and count; the missed ones; calling back;
/// each state's phase, what it writes, and its drawing in both directions and at the largest text size.
@MainActor
struct CallsPageTests {
    private let now = SampleChats.moment

    @Test("The calls come newest first, each with which way it went, voice or video, how it ended and how often")
    func rows() throws {
        let rows = CallHistory(.recent, now: now).rows
        #expect(rows.map(\.id) == ["k1", "k2", "k3", "k4", "k5", "k6", "k7", "k8"])
        let missedVideo = try #require(rows.first)
        #expect(missedVideo.name == "Priya")
        #expect(missedVideo.hasVideo)
        #expect(missedVideo.outcome == .missed)
        #expect(missedVideo.image == SampleChats.featured.photo)
        #expect(rows[1].callCount == 3)
        #expect(rows[2].direction == .outgoing)
        #expect(rows[2].duration == .seconds(272))
        #expect(rows[6].name == "Weekend trek")
        #expect(rows[7].name == SampleChats.contact("c110").phone, "a stranger shows by their number")
    }

    @Test("Missed shows only the calls the person missed, and All everything again")
    func missed() {
        var history = CallHistory(.missed, now: now)
        #expect(history.rows.map(\.id) == ["k1", "k2", "k8"])
        history.filter = .all
        #expect(history.rows.count == 8)
    }

    @Test("A row calls back who the call was with, a person or a group, with video where the call had it")
    func callingBack() throws {
        let history = CallHistory(.recent, now: now)
        let priya = try #require(history.call("k1"))
        #expect(priya.subject == .person(SampleChats.featured))
        #expect(priya.hasVideo)
        #expect(history.call("k7")?.subject == .group(SampleChats.group("g201")))
    }

    @Test("Each state is shown in its phase; a failed load loads again", arguments: [
        (CallsState.recent, ContentPhase.loaded),
        (.missed, .loaded),
        (.empty, .empty),
        (.offline, .offline(lastUpdated: SampleChats.moment.addingTimeInterval(-5 * 60))),
        (.failed, .failed),
        (.loading, .loading)
    ])
    func phases(state: CallsState, phase: ContentPhase) {
        var history = CallHistory(state, now: now)
        #expect(history.phase == phase)
        history.reload()
        if state == .failed {
            #expect(history.phase == .loaded)
        }
    }

    @Test("Each state is drawn under its template's phase, and nothing written carries who called",
          arguments: [
              (CallsState.recent, "appeared phase=loaded"),
              (.missed, "appeared phase=loaded"),
              (.empty, "appeared phase=empty"),
              (.offline, "appeared phase=offline"),
              (.failed, "appeared phase=failed"),
              (.loading, "appeared phase=loading")
          ])
    func states(state: CallsState, appeared: String) {
        let entries = PageChecks.entries(of: NavigationStack { CallsPage(state: state, now: now) })
        let written = PageChecks.written(entries, in: ListTemplateEvents.category)
        #expect(written.first == Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.chatWords)
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left", arguments: CallsState.allCases)
    func draws(state: CallsState) throws {
        try PhoneScreen.expectDraws(CallsPage(state: state, now: now))
    }

    @Test("At the largest text size the calls still draw inside a phone's screen, in both directions")
    func largestText() throws {
        try PhoneScreen.expectDraws(CallsPage(state: .recent, now: now).environment(\.dynamicTypeSize, .accessibility5))
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: CallsPage(state: .recent, now: now).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
