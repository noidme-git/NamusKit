import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// `disabledReason(_:)`: a control that can't be used now says why, under itself and to VoiceOver as its hint, the one
/// place the kit turns a reason into a disabled control people understand.
@MainActor
struct DisabledReasonTests {
    static let reason = "Return window closed on 2 Dec"

    /// A square red where the views around it are enabled and blue where they're disabled: what the control under the
    /// modifier is told.
    private struct EnabledSquare: View {
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            Color(isEnabled ? ComponentDirection.red : ComponentDirection.blue)
                .frame(width: 40, height: 20)
        }
    }

    static func pixels(_ view: some View, direction: LayoutDirection = .leftToRight) throws -> Pixels {
        try ComponentDirection.draw(view, in: .solid, direction: direction)
    }

    @Test("A reason disables the control under it; none leaves it as the views around it say")
    func disables() throws {
        let disabled = try Self.pixels(EnabledSquare().disabledReason(Text(verbatim: Self.reason)))
        #expect(!disabled.rows(showing: ComponentDirection.blue).isEmpty)
        #expect(disabled.rows(showing: ComponentDirection.red).isEmpty)
        let enabled = try Self.pixels(EnabledSquare().disabledReason(nil))
        #expect(!enabled.rows(showing: ComponentDirection.red).isEmpty)
        #expect(enabled.rows(showing: ComponentDirection.blue).isEmpty)
    }

    @Test("The reason shows under the control, from its leading edge, in every theme and direction",
          arguments: Theme.Family.allCases, ComponentDirection.directions)
    func under(family: Theme.Family, direction: LayoutDirection) throws {
        let view = Color(ComponentDirection.red)
            .frame(width: 160, height: 20)
            .disabledReason(ComponentDirection.probe(ComponentDirection.blue))
        let pixels = try ComponentDirection.draw(view, in: family, direction: direction)
        let control = pixels.rows(showing: ComponentDirection.red)
        let reason = pixels.rows(showing: ComponentDirection.blue)
        let lastControlRow = try #require(control.last)
        let firstReasonRow = try #require(reason.first)
        #expect(firstReasonRow > lastControlRow, "\(family), \(direction)")
        try ComponentDirection.expect(
            ComponentDirection.blue,
            isLeading: true,
            in: view,
            family: family,
            direction: direction
        )
    }

    @Test("VoiceOver reads the reason as the control's hint, and skips the words drawn under it")
    func hint() {
        let accessibility = DisabledReasonLook.accessibility(Text(verbatim: Self.reason))
        #expect(AccessibilityWords(accessibility).hint == Self.reason)
        #expect(DisabledReasonLook.accessibility(nil) == ViewAccessibility())
        let button = Button(String("Return")) {}
            .buttonStyle(.secondary)
            .disabledReason(Text(verbatim: Self.reason))
        let applied = AppliedAccessibilityReading.values(in: button)
        #expect(applied.contains { AccessibilityWords($0).hint == Self.reason })
        #expect(applied.contains(.hidden), "the words under it are the hint's, read once")
        #expect(applied.contains(ButtonChromeLook.labelAccessibility), "the button still reads by its title")
    }

    @Test("It writes shown at debug as a reason appears or is given, never its words; nothing without one")
    func logs() {
        let log = ComponentLog()
        func view(_ reason: String?) -> some View {
            Button(String("Return")) {}
                .disabledReason(reason.map { Text(verbatim: $0) })
                .log(log.log)
        }
        let stage = Stage(view(nil))
        stage.show(view(Self.reason))
        stage.show(view(nil))
        _ = Stage(view(Self.reason))
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "shown"),
            LogCoverageTests.Written(.debug, "shown")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == DisabledReasonEvents.category })
        #expect(!log.sink.entries.contains { $0.message.contains("Return") })
    }

    @Test(
        "A reason in each script shows whole under a narrow button, at both sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { reason in
            Button(sample.label) {}
                .buttonStyle(.secondary)
                .disabledReason(reason)
        }
    }
}
