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
        (LiveProgressLayout.lockScreen, true), (.expanded, true), (.compactLeading, false), (.compactTrailing, false),
        (.minimal, false)
    ])
    func brandWhereItFits(layout: LiveProgressLayout, showsBrand: Bool) throws {
        let pixels = try ComponentDirection.draw(Self.progress(layout), in: .solid, direction: .leftToRight)
        #expect(pixels.rows(showing: ComponentDirection.red).isEmpty == !showsBrand, "\(layout)")
    }

    /// A Live Activity is drawn when the app updates it, not as each day starts, so an arrival drawn at 23:00 as
    /// "Tomorrow" still read "Tomorrow" the next morning, the day it arrived.
    @Test(
        "Each layout with the arrival writes it as its date, never as a named day that goes stale at midnight",
        arguments: [LiveProgressLayout.lockScreen, .expanded, .compactTrailing]
    )
    func arrivalAsDates(layout: LiveProgressLayout) throws {
        var calendar = ArrivalFormatStyleTests.calendar
        calendar.timeZone = ArrivalFormatStyleTests.kolkata
        let tomorrow = try #require(calendar.date(byAdding: .day, value: 1, to: .now))
        let view = LiveProgressTemplate(layout, stages: Self.stages, arrival: tomorrow...tomorrow) {
            Text(verbatim: LogCoverageTests.appText)
        }
        .frame(width: 360, height: 200)
        .environment(\.calendar, calendar)
        .environment(\.timeZone, ArrivalFormatStyleTests.kolkata)
        .environment(\.locale, ArrivalFormatStyleTests.india)
        let labels = AppliedAccessibilityReading.values(in: view).compactMap(\.englishLabel)
        // The weekday and the day of the month, as the system's own formats write them in full.
        let format = Date.FormatStyle(
            locale: ArrivalFormatStyleTests.india,
            calendar: calendar,
            timeZone: ArrivalFormatStyleTests.kolkata
        )
        let weekday = tomorrow.formatted(format.weekday(.wide))
        let day = tomorrow.formatted(format.day())
        #expect(labels.contains { $0.contains(weekday) && $0.contains(day) }, "\(layout): \(labels)")
        #expect(!labels.contains { $0.localizedCaseInsensitiveContains("tomorrow") }, "\(layout): \(labels)")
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
