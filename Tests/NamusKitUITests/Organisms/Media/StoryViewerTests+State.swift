import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A story viewer's state as the stories and the system change under it: it tells the app it's paused while VoiceOver
/// or Switch Control runs, its footer starts afresh for each story, and its X button stays with nothing to show.
extension StoryViewerTests {
    /// The stories each footer came to show for, in order: a footer that starts afresh appears again for each.
    @MainActor
    final class Footers {
        var appeared: [Story.ID] = []
    }

    /// A viewer whose footer writes down each story it appears for.
    static func viewer(_ record: Record, footers: Footers) -> some View {
        StoryViewer(stories, position: record.binding) { _, item in
            Text(verbatim: item.id)
        } footer: { story in
            Text(verbatim: "Reply")
                .onAppear { footers.appeared.append(story.id) }
        } onPauseChange: {
            record.pauses.append($0)
        } onDismiss: {
            record.dismissed += 1
        }
        .frame(width: 390, height: 700)
    }

    @Test("Drawn, it tells the app it's paused while VoiceOver or Switch Control runs, and that it plays on after")
    func pausesForAssistiveTechnology() {
        let record = Record(Self.at("asha"))
        let log = ComponentLog()
        let running = { (isRunning: Bool) in
            Self.viewer(record).environment(\.assistiveTechnologyOverride, isRunning).log(log.log)
        }
        let stage = Stage(running(true))
        #expect(record.pauses == [true], "paused from the start")
        stage.show(running(false))
        #expect(record.pauses == [true, false], "plays on once neither runs")
        #expect(log.written.filter { $0.message.hasPrefix("paused") } == [
            Written(.debug, "paused isOn=true"),
            Written(.debug, "paused isOn=false")
        ])
        let plays = Record(Self.at("asha"))
        _ = Stage(Self.viewer(plays).environment(\.assistiveTechnologyOverride, false))
        #expect(plays.pauses.isEmpty, "nothing to say at a start that plays")
    }

    /// The footer sat in the same place for every story, so a reply typed under one person's update stayed in the
    /// field under the next person's, and sending it went to them.
    @Test("The footer starts afresh for each story, so nothing typed under one person's item stays under the next's")
    func footerPerStory() {
        let record = Record(Self.at("asha", 1))
        let footers = Footers()
        let stage = Stage(Self.viewer(record, footers: footers))
        #expect(footers.appeared == ["asha"])
        record.position = Self.at("asha", 2)
        stage.show(Self.viewer(record, footers: footers))
        #expect(footers.appeared == ["asha"], "the same story's next item keeps its footer")
        record.position = Self.at("meera", 0)
        stage.show(Self.viewer(record, footers: footers))
        #expect(footers.appeared == ["asha", "meera"], "the next story's footer is a new one")
    }

    /// With no item to show, it drew only its background: no X button and nothing to tap, so a sighted person had no
    /// way out of a full-screen viewer.
    @Test(
        "With no story to show, before they load or once the last item went, the X button alone still closes it",
        arguments: [[Story](), [Story(id: "me", name: "Me", items: [])]]
    )
    func nothingToShow(stories: [Story]) throws {
        let record = Record(Self.at("me"))
        let log = ComponentLog()
        let drawn = DrawnAccessibility(Self.viewer(record, stories: stories).log(log.log))
        try drawn.activate(named: "Close")
        #expect(record.dismissed == 1)
        #expect(log.written.contains(Written(.notice, "dismissed reason=closeButton")))
        #expect(!drawn.applied.contains(StoryViewerLook.itemAccessibility), "no item, so no Next or Previous")
        try drawn.escape { $0 == StoryViewerLook.accessibility }
        #expect(record.dismissed == 2, "VoiceOver's escape closes it too")
    }
}
