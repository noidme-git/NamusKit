import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct StepProgressTests {
    /// Three steps titled "One", "Two" and "Three" in `statuses`.
    static func steps(_ statuses: [ProgressStep.Status]) -> [ProgressStep] {
        zip(["One", "Two", "Three"], statuses).map { title, status in
            ProgressStep(id: title, title: Text(verbatim: title), status: status)
        }
    }

    @Test("The step the task is at is the first current or failed one, and none before it starts or once it's done")
    func focus() {
        #expect(StepProgressLook.focus(of: Self.steps([.complete, .current, .upcoming]))
            == StepProgressLook.Focus(index: 1, status: .current))
        #expect(StepProgressLook.focus(of: Self.steps([.complete, .failed, .upcoming]))
            == StepProgressLook.Focus(index: 1, status: .failed))
        #expect(StepProgressLook.focus(of: Self.steps([.complete, .complete, .complete])) == nil)
        #expect(StepProgressLook.focus(of: Self.steps([.upcoming, .upcoming, .upcoming])) == nil)
    }

    /// The bar was an unnamed container, so VoiceOver never said what it had entered.
    @Test("The bar is a group named \"Steps\"")
    func groupName() {
        #expect(StepProgressLook.accessibility.element == .container)
        #expect(StepProgressLook.accessibility.englishLabel == "Steps")
        let applied = AppliedAccessibilityReading.values(in: StepProgress(Self.steps([.current, .upcoming, .upcoming])))
        #expect(applied.contains(StepProgressLook.accessibility))
    }

    @Test(
        "Each step reads its title, then its place and status in words",
        arguments: [
            (ProgressStep.Status.upcoming, "Step 2 of 3, not started"),
            (.current, "Step 2 of 3, current"),
            (.complete, "Step 2 of 3, done"),
            (.failed, "Step 2 of 3, failed")
        ]
    )
    func words(status: ProgressStep.Status, value: String) {
        let step = ProgressStep(id: "two", title: Text(verbatim: "Address"), status: status)
        let accessibility = StepProgressLook.accessibility(of: step, at: 1, count: 3, isButton: false)
        #expect(accessibility.label.words?.spokenEnglish == "Address")
        #expect(accessibility.englishValue == value)
        #expect(accessibility.element == .ignoringParts)
        #expect(accessibility.traits == (status == .current ? .isSelected : []))
    }

    @Test("A step people go back to is a button, named by its words; the others aren't buttons")
    func buttons() {
        let steps = Self.steps([.complete, .current, .upcoming])
        let button = StepProgressLook.accessibility(of: steps[0], at: 0, count: 3, isButton: true)
        #expect(button.element == .asDrawn)
        let applied = AppliedAccessibilityReading.values(in: StepProgress(steps) { _ in })
        #expect(applied.contains(button))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        #expect(applied.contains(StepProgressLook.accessibility(of: steps[1], at: 1, count: 3, isButton: false)))
        let readOnly = AppliedAccessibilityReading.values(in: StepProgress(steps))
        #expect(!readOnly.contains(ButtonChromeLook.labelAccessibility))
    }

    @Test("The step the task reaches is announced through the environment's announcer, and written with its number")
    func announcesThroughAnnouncer() {
        let sink = InMemoryLogSink()
        let heard = HeardAnnouncements()
        StepProgressLook.announce(
            StepProgressLook.Focus(index: 1, status: .current),
            count: 3,
            in: Locale(identifier: "en"),
            announcer: Announcer { heard.announce($0) },
            events: StepProgressEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        )
        #expect(heard.words == ["Step 2 of 3, current"])
        #expect(sink.entries.map(\.message) == ["currentChanged step=2 status=current"])
    }

    @Test("Going back to a step writes its number, then hands its identifier to the app")
    func select() {
        let sink = InMemoryLogSink()
        let events = StepProgressEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        var chosen: ProgressStep.ID?
        StepProgress.select(Self.steps([.complete])[0], at: 0, events: events) { chosen = $0 }
        #expect(chosen == "One")
        #expect(sink.entries.map(\.message) == ["stepTapped step=1"])
    }

    @Test(
        "The first step is at the leading edge: the left, or the right right to left, in every theme",
        arguments: Theme.Family.allCases
    )
    func mirrors(family: Theme.Family) throws {
        for direction in [LayoutDirection.leftToRight, .rightToLeft] {
            // Only the current step's marker is filled with the accent.
            let fill = family.theme.palette(for: .light).accent.fill
            let view = StepProgress(Self.steps([.current, .upcoming, .upcoming]))
                .frame(width: 300)
                .theme(family.theme)
                .environment(\.colorScheme, .light)
                .environment(\.layoutDirection, direction)
            let image = try #require(OffscreenDrawing.image(of: view))
            let pixels = try #require(Pixels(image))
            let third = pixels.width / 3
            let left = pixels.count(of: fill, inColumns: 0..<third)
            let right = pixels.count(of: fill, inColumns: (pixels.width - third)..<pixels.width)
            if direction == .leftToRight {
                #expect(left > 0 && right == 0, "\(family)")
            } else {
                #expect(right > 0 && left == 0, "\(family)")
            }
        }
    }
}
