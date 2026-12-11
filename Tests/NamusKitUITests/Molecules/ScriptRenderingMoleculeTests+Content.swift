import SwiftUI
import Testing
@testable import NamusKitUI

/// The content and progress molecules, with their words in Hindi, Tamil and Telugu, at the default text size and the
/// largest, at their ideal width and on a narrow phone: the words show whole, wrapped rather than cut short, over
/// nothing but the view's background, and nothing is drawn outside the view.
extension ScriptRenderingMoleculeTests {
    @Test(
        "A section header's title, beside its count and action, shows whole and draws over neither",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func sectionHeader(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ScriptRenderingTests.checkTitle(sample.title, textSize: textSize, width: Self.narrowWidth) { title in
            SectionHeader(title, count: 12, actionTitle: Text(verbatim: sample.label)) {}
        }
    }

    @Test(
        "Words shown whole show every line, and draw over nothing",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func expandableText(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ScriptRenderingTests.checkTitle(sample.title, textSize: textSize, width: Self.narrowWidth) { title in
            ExpandableText(title, collapsedLines: 2, isExpanded: .constant(true))
        }
    }

    @Test(
        "A fact's label, beside its value or above it at large sizes, shows whole and draws over neither",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func factRow(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ScriptRenderingTests.checkTitle(sample.title, textSize: textSize, width: Self.narrowWidth) { title in
            FactRow(Fact(id: "fact", label: title, value: .shown(Text(verbatim: sample.label))))
        }
        try ScriptRenderingTests.checkTitle(sample.title, textSize: textSize, width: Self.narrowWidth) { title in
            FactRow(Fact(id: "fact", label: title, value: .shown(Text(verbatim: sample.label))), isEmphasized: true)
        }
    }

    @Test(
        "Tags, highlighted or not, wrap onto lines in a narrow space, each whole, and draw nothing outside the list",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func tagList(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        func drawn(_ title: String) throws -> ScriptDrawing.Drawn {
            let list = TagList([sample.label, title, sample.name], highlighted: [title])
            return try ScriptDrawing.draw(list, textSize: textSize, width: Self.narrowWidth)
        }
        // A chip takes one line at the default sizes, so a long tag wraps only at accessibility sizes.
        let tag = textSize.isAccessibilitySize ? sample.title : sample.label
        let whole = try drawn(tag)
        #expect(whole.pixels.isVisible(inside: whole.frame))
        #expect(!whole.overflows)
        // A tag cut short ends in an ellipsis whatever follows it, so one more letter would draw nothing more.
        #expect(ScriptDrawing.differ(whole, try drawn(tag + "W")), "a tag is cut short")
    }

    @Test(
        "The current step's title shows whole under its marker, or alone under the bar at large sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func stepProgress(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ScriptRenderingTests.checkTitle(sample.title, textSize: textSize, width: Self.narrowWidth) { title in
            StepProgress(Self.steps(current: title, others: sample.label))
        }
    }

    @Test(
        "A history's latest title shows whole beside its marker and draws over neither",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func statusTimeline(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ScriptRenderingTests.checkTitle(sample.title, textSize: textSize, width: Self.narrowWidth) { title in
            StatusTimeline(Self.steps(current: title, others: sample.label), expandsDetails: false)
        }
    }

    @Test(
        "A countdown's ended words show whole beside its symbol and draw over neither",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func countdown(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let now = CountdownTests.now
        try ScriptRenderingTests.checkTitle(sample.title, textSize: textSize, width: Self.narrowWidth) { title in
            CountdownLine(now: now, end: now.addingTimeInterval(-60), warning: 3_600, endedText: title)
        }
    }

    /// Four steps, the second current and titled `current`, the others titled `others`.
    private static func steps(current: Text, others: String) -> [ProgressStep] {
        let statuses: [ProgressStep.Status] = [.complete, .current, .upcoming, .upcoming]
        return statuses.enumerated().map { index, status in
            ProgressStep(
                id: "\(index)",
                title: status == .current ? current : Text(verbatim: others),
                status: status
            )
        }
    }
}
