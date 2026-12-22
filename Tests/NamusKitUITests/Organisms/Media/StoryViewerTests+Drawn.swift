import SwiftUI
import Testing
@testable import NamusKitUI

/// A story viewer drawn: whole in every theme and direction, and its bars and its name inside a narrow phone at every
/// text size, in every script.
extension StoryViewerTests {
    @Test(
        "It draws whole in every theme, in either direction, with its bars, its name and its footer",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        let record = Record(Self.at("asha", 1))
        let viewer = StoryViewer(Self.stories, position: record.binding, progress: 0.4) { _, item in
            Text(verbatim: item.id)
        } footer: { _ in
            Text(verbatim: "Reply")
        } onPauseChange: { _ in
        } onDismiss: {
        }
        // Full screen, the theme's shadow under a bar falls past the screen's edge: the room around keeps it in view.
        try ComponentDirection.expectDraws(
            viewer.padding(20),
            width: 390,
            height: 700,
            family: family,
            direction: direction
        )
    }

    @Test("At the largest text size its bars stay inside a narrow phone", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            Self.viewer(Record(Self.at("asha")), width: ComponentScripts.narrowWidth - 40).padding(20),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "A name in each script, and its time, show inside a narrow phone at every size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let story = Story(id: "s", name: sample.title, items: [Story.Item(id: "1", date: Self.now)])
        let viewer = StoryViewer([story], position: .constant(Self.at("s")), progress: 0.5) { _, _ in
            Color.clear
        } onPauseChange: { _ in
        } onDismiss: {
        }
        try ComponentScripts.expectInside(
            viewer.frame(width: ComponentScripts.narrowWidth, height: 600),
            textSize: textSize,
            locale: sample.nativeDigits,
            width: ComponentScripts.narrowWidth
        )
    }
}
