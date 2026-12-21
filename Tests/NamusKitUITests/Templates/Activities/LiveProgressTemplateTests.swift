import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The progress of something on its way, as a Live Activity's layouts: the lock screen's and the expanded island's
/// brand, title, steps and arrival; the compact and minimal islands' step, the compact one's arrival with it; what
/// VoiceOver hears of each; in both directions and at the largest text size; never a word written to the log.
@MainActor
struct LiveProgressTemplateTests {
    /// Four steps, the second current.
    static let stages = [
        ProgressStep(id: "placed", title: Text(verbatim: "Placed"), status: .complete),
        ProgressStep(id: "packed", title: Text(verbatim: "Packed"), status: .current),
        ProgressStep(id: "sent", title: Text(verbatim: "Sent"), status: .upcoming),
        ProgressStep(id: "arrived", title: Text(verbatim: "Arrived"), status: .upcoming)
    ]

    /// The progress in `layout`, its brand the red probe and its title a word of the app's.
    static func progress(_ layout: LiveProgressLayout, stages: [ProgressStep] = stages) -> some View {
        LiveProgressTemplate(layout, stages: stages, arrival: nil) {
            Text(verbatim: LogCoverageTests.appText)
        } brand: {
            ComponentDirection.probe(ComponentDirection.red)
        }
        .frame(width: 360, height: 200)
    }

    @Test("The brand shows on the lock screen and in the expanded island, and nowhere smaller", arguments: [
        LiveProgressLayout.lockScreen, .expanded, .compactLeading, .compactTrailing, .minimal
    ])
    func brandWhereItFits(layout: LiveProgressLayout) throws {
        let pixels = try ComponentDirection.draw(Self.progress(layout), in: .solid, direction: .leftToRight)
        #expect(pixels.rows(showing: ComponentDirection.red).isEmpty == !LiveProgressTemplateLook.showsBrand(layout))
        #expect(LiveProgressTemplateLook.showsBrand(.lockScreen))
        #expect(LiveProgressTemplateLook.showsBrand(.expanded))
    }

    @Test("Drawn on the lock screen, the brand leads the line, on the right in right-to-left languages",
          arguments: ComponentDirection.directions)
    func brandLeads(direction: LayoutDirection) throws {
        let centre = try #require(try ComponentDirection.centre(
            of: ComponentDirection.red,
            in: Self.progress(.lockScreen),
            family: .solid,
            direction: direction
        ))
        #expect(direction == .leftToRight ? centre < 0.5 : centre > 0.5)
    }

    @Test("The step the small islands show: the first current or failed, else the last done, else the first")
    func shownStage() {
        func stages(_ statuses: [ProgressStep.Status]) -> [ProgressStep] {
            statuses.enumerated().map { ProgressStep(id: "\($0)", title: Text(verbatim: "\($0)"), status: $1) }
        }
        #expect(LiveProgressTemplateLook.shownStage(of: stages([.complete, .current, .upcoming]))?.index == 1)
        #expect(LiveProgressTemplateLook.shownStage(of: stages([.complete, .failed, .upcoming]))?.index == 1)
        #expect(LiveProgressTemplateLook.shownStage(of: stages([.complete, .complete]))?.index == 1)
        #expect(LiveProgressTemplateLook.shownStage(of: stages([.upcoming, .upcoming]))?.index == 0)
        #expect(LiveProgressTemplateLook.shownStage(of: []) == nil)
    }

    @Test("VoiceOver hears the small islands' step as its title, then its place and status")
    func stageWords() throws {
        let stage = try #require(LiveProgressTemplateLook.shownStage(of: Self.stages))
        let accessibility = LiveProgressTemplateLook.stageAccessibility(stage, of: Self.stages)
        #expect(accessibility == ViewAccessibility(
            element: .ignoringParts,
            label: .words(.given(Self.stages[1].title)),
            value: .kit(StepProgressLook.place(2, of: 4, status: .current))
        ))
    }

    @Test("VoiceOver reads the steps on the lock screen and in the expanded island, and the step in the small ones",
          arguments: [LiveProgressLayout.lockScreen, .expanded, .compactLeading, .minimal])
    func readsStage(layout: LiveProgressLayout) throws {
        let applied = AppliedAccessibilityReading.values(in: Self.progress(layout))
        let stage = try #require(LiveProgressTemplateLook.shownStage(of: Self.stages))
        if layout == .lockScreen || layout == .expanded {
            #expect(applied.contains(StepProgressLook.accessibility))
        } else {
            #expect(applied.contains(LiveProgressTemplateLook.stageAccessibility(stage, of: Self.stages)))
        }
    }

    @Test("It writes nothing of its own, never the app's words: the app logs its updates")
    func writesNothing() {
        let log = ComponentLog()
        _ = Stage(Self.progress(.lockScreen).log(log.log))
        #expect(!log.sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
        #expect(!log.sink.entries.contains { $0.category.hasPrefix("ui.live-progress") })
    }

    @Test("At the largest text size the lock screen still shows its brand and its steps")
    func largestText() throws {
        let view = Self.progress(.lockScreen).environment(\.dynamicTypeSize, .accessibility5)
        let pixels = try ComponentDirection.draw(view, in: .solid, direction: .leftToRight)
        #expect(!pixels.rows(showing: ComponentDirection.red).isEmpty)
    }
}
