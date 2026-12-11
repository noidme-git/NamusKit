import SwiftUI
import Testing
@testable import NamusKitUI

/// The conversation and call molecules, with their words in Hindi, Tamil and Telugu, at the default text size and the
/// largest, at their ideal width and on a narrow phone: the words show whole, wrapped rather than cut short, over
/// nothing but the view's background, and nothing is drawn outside the view.
extension ScriptRenderingMoleculeTests {
    @Test(
        "A notice's words, beside its symbol and action, show whole and draw over neither",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func inlineNotice(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ScriptRenderingTests.checkTitle(sample.title, textSize: textSize, width: Self.narrowWidth) { title in
            InlineNotice(title, systemImage: "lock.fill", action: InlineNotice.Action(Text(verbatim: sample.label)) {})
        }
        try ScriptRenderingTests.checkTitle(sample.title, textSize: textSize, width: Self.narrowWidth) { title in
            InlineNotice(title, style: .band)
        }
    }

    @Test(
        "An action tile's word, under its symbol, shows whole and draws over neither",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func actionTile(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ScriptRenderingTests.checkTitle(sample.label, textSize: textSize, width: ScriptRenderingTests.labelWidth) {
            ActionTile($0, systemImage: "phone.fill", badgeCount: 3) {}
        }
    }

    @Test(
        "A call's status, under the name, shows whole and draws over neither",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func callHeader(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ScriptRenderingTests.checkTitle(sample.title, textSize: textSize, width: Self.narrowWidth) { status in
            CallHeader(sample.name, status: status)
        }
    }

    @Test(
        "A call's header and row, named in the script, draw whole and inside their frame",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func callNames(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let call = CallSummary(
            id: "script",
            name: sample.name,
            direction: .incoming,
            outcome: .missed,
            callCount: 3,
            date: CallMoleculeTests.moment
        )
        for view in [
            AnyView(CallRow(call, onCall: {}, onInfo: {})),
            AnyView(CallHeader(sample.name, status: Text(verbatim: sample.label)))
        ] {
            let drawn = try ScriptDrawing.draw(view, textSize: textSize, width: Self.narrowWidth)
            #expect(drawn.pixels.isVisible(inside: drawn.frame))
            #expect(!drawn.overflows)
        }
    }

    @Test(
        "A reaction strip's counts, in the script's own digits, stay inside it",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func reactionCounts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let strip = ReactionStrip(
            ["👍", "😂", "🎉", "🙏"].map { ReactionSummary(.emoji($0), count: 1_207) },
            onTap: { _ in },
            onShowAll: {}
        )
        let native = try ScriptDrawing.draw(strip, textSize: textSize, locale: sample.nativeDigits, width: 200)
        #expect(native.pixels.isVisible(inside: native.frame))
        #expect(!native.overflows)
    }
}
