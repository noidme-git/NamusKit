import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// An action bar's action that can't be taken now, with the app's reason: dimmed, its reason under the bar and read as
/// its hint.
@MainActor
struct ActionBarReasonTests {
    static let reason = "Return window closed on 2 Dec"

    @Test("A reason disables its action whatever isEnabled says; without one, isEnabled decides")
    func reasonDisables() {
        let reason = Text(verbatim: Self.reason)
        #expect(ActionBarLook.isDisabled(BarAction(String("Return"), disabledReason: reason) {}, isLoading: false))
        #expect(ActionBarLook.isDisabled(
            BarAction(String("Return"), isEnabled: true, disabledReason: reason) {},
            isLoading: false
        ))
        #expect(ActionBarLook.isDisabled(BarAction(Text(verbatim: "Return"), isEnabled: false) {}, isLoading: false))
        #expect(!ActionBarLook.isDisabled(BarAction(String("Return"), disabledReason: nil) {}, isLoading: false))
    }

    @Test("The button reads the reason as its hint, and the words drawn under the bar are skipped")
    func hint() {
        let bar = ActionBar(
            primary: BarAction(String("Return"), disabledReason: Text(verbatim: Self.reason)) {},
            secondary: BarAction(String("Exchange")) {}
        )
        let applied = AppliedAccessibilityReading.values(in: bar.frame(width: 360))
        let hints = applied.compactMap { AccessibilityWords($0).hint }
        #expect(hints == [Self.reason], "one hint, on the action it explains")
        #expect(applied.contains(.hidden))
        #expect(applied.contains(ActionBarLook.accessibility))
    }

    @Test(
        "The reason shows under the bar's buttons and summary, from its leading edge, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func underTheBar(family: Theme.Family, direction: LayoutDirection) throws {
        let bar = ActionBar(
            primary: BarAction(String("Return"), disabledReason: ComponentDirection.probe(ComponentDirection.blue)) {}
        ) {
            ComponentDirection.probe(ComponentDirection.red, squares: 12)
        }
        .frame(width: 360)
        let pixels = try ComponentDirection.draw(bar, in: family, direction: direction)
        let summary = try #require(pixels.rows(showing: ComponentDirection.red).last)
        let reason = try #require(pixels.rows(showing: ComponentDirection.blue).first)
        #expect(reason > summary, "\(family), \(direction)")
        try ComponentDirection.expect(
            ComponentDirection.blue,
            isLeading: true,
            in: bar,
            family: family,
            direction: direction
        )
    }

    @Test("Two actions' reasons show in the order the actions are read: the secondary's, then the primary's")
    func order() throws {
        let bar = ActionBar(
            primary: BarAction(String("Pay"), disabledReason: ComponentDirection.probe(ComponentDirection.blue)) {},
            secondary: BarAction(String("Save"), disabledReason: ComponentDirection.probe(ComponentDirection.red)) {}
        )
        .frame(width: 360)
        let pixels = try ComponentDirection.draw(bar, in: .solid, direction: .leftToRight)
        let secondary = try #require(pixels.rows(showing: ComponentDirection.red).last)
        let primary = try #require(pixels.rows(showing: ComponentDirection.blue).first)
        #expect(primary > secondary)
    }

    @Test("It writes each disabled action at debug as it shows or turns disabled, whether it has a reason, never it")
    func logs() {
        let log = ComponentLog()
        func bar(primaryReason: String?, secondaryEnabled: Bool) -> some View {
            ActionBar(
                primary: BarAction(String("Pay"), disabledReason: primaryReason.map { Text(verbatim: $0) }) {},
                secondary: BarAction(String("Save"), isEnabled: secondaryEnabled) {}
            )
            .log(log.log)
        }
        let stage = Stage(bar(primaryReason: Self.reason, secondaryEnabled: true))
        stage.show(bar(primaryReason: nil, secondaryEnabled: true))
        stage.show(bar(primaryReason: nil, secondaryEnabled: false))
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "disabledShown kind=primary hasReason=true"),
            LogCoverageTests.Written(.debug, "disabledShown kind=secondary hasReason=false")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains("Return") })
    }

    @Test(
        "A reason in each script shows whole under a narrow bar, at both sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { reason in
            ActionBar(primary: BarAction(String(sample.label), disabledReason: reason) {})
        }
    }

    @Test("The gallery shows a bar whose action says why it can't be taken")
    func sample() {
        #expect(DisplaySample.allCases.contains(.actionBarDisabledReason))
    }
}
