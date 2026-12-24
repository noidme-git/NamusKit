import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The app's own actions on a line in the cart, such as buying it now: buttons after the row's own, in the text
/// style, each its own element, which VoiceOver and Voice Control reach by its title, written by its place.
extension CartRowTests {
    /// The app's two actions, buying the line now and sharing it, each noting its run in `ran`.
    static func appActions(
        _ ran: HeldValue<[String]>,
        buyTitle: Text = Text(verbatim: "Buy this now")
    ) -> [MenuAction] {
        [
            MenuAction(id: "buy", buyTitle) { ran.value.append("buy") },
            MenuAction(id: "share", Text(verbatim: "Share"), systemImage: "square.and.arrow.up") {
                ran.value.append("share")
            }
        ]
    }

    /// `line` in the cart with the app's `actions`, as wide as a phone's row.
    static func inCart(_ line: CartLine, actions: [MenuAction]) -> some View {
        CartRow(line, quantity: .constant(1), onSaveForLater: {}, actions: actions, onRemove: {}).frame(width: 360)
    }

    // MARK: - The app's actions (X51)

    /// Offered only as the words' actions, the app's buttons would be hidden from touch and from Voice Control.
    @Test("Each of the app's actions is a button of its own, read by its title, after the stepper, in the app's order")
    func actionsDrawn() throws {
        let ran = HeldValue<[String]>([])
        let values = AppliedAccessibilityReading.values(in: Self.inCart(Self.detailed, actions: Self.appActions(ran)))
        let plain = AppliedAccessibilityReading.values(in: Self.inCart(Self.detailed, actions: []))
        #expect(values.filter(\.isControl).count == plain.filter(\.isControl).count + 2, "two buttons of their own")
        func index(of title: String) throws -> Int {
            let found = values.firstIndex { $0.activation != nil && AccessibilityWords($0).label == title }
            return try #require(found, "\(title)")
        }
        let stepper = try #require(values.firstIndex { $0.adjustment != nil })
        let buy = try index(of: "Buy this now")
        let share = try index(of: "Share")
        #expect(stepper < buy && buy < share, "after the stepper, in the app's order")
        #expect(AccessibilityWords(values[share]).inputLabels == ["Share"], "Voice Control answers to its title")
        let named = values.flatMap(\.actions).map { $0.name.spokenEnglish }
        #expect(!named.contains("Buy this now"), "not the words' action")
        #expect(ran.value.isEmpty, "drawing runs nothing")
    }

    @Test("Activating an action runs the app's once and writes its place at info, never its identifier or its title")
    func actionTapped() throws {
        let log = ComponentLog()
        let ran = HeldValue<[String]>([])
        let drawn = DrawnAccessibility(Self.inCart(Self.detailed, actions: Self.appActions(ran)).log(log.log))
        try drawn.activate(named: "Share")
        try drawn.activate(named: "Buy this now")
        #expect(ran.value == ["share", "buy"])
        let own = log.sink.entries.filter { $0.category == CartRowEvents.category }.map(Written.init)
        #expect(own == [
            Written(.info, "actionTapped index=1 item=<redacted>"),
            Written(.info, "actionTapped index=0 item=<redacted>")
        ])
        #expect(!log.written.contains { entry in
            ["share", "Share", "buy", "Buy", "line-1"].contains { entry.message.contains($0) }
        })
    }

    /// Run by its place, an action that moved would run another in its stead.
    @Test("An action the app no longer gives runs nothing and writes nothing")
    func actionGone() {
        let log = ComponentLog()
        let ran = HeldValue<[String]>([])
        let actions = Self.appActions(ran)
        CartRowLook.runAction("gone", in: actions, lineID: "line-1", events: CartRowEvents(log: log.log))
        #expect(ran.value.isEmpty)
        #expect(log.written.isEmpty)
        CartRowLook.runAction("share", in: actions, lineID: "line-1", events: CartRowEvents(log: log.log))
        #expect(ran.value == ["share"])
        #expect(log.written == [Written(.info, "actionTapped index=1 item=<redacted>")])
    }

    @Test(
        "The app's actions show under the line's words, in either direction, in every theme",
        arguments: ComponentDirection.directions
    )
    func actionsUnderWords(direction: LayoutDirection) throws {
        let ran = HeldValue<[String]>([])
        let row = Self.inCart(Self.withIssue(Self.blue), actions: Self.appActions(ran, buyTitle: Self.red))
        for family in [Theme.Family.solid, .outlined] {
            let action = try Self.redAgainstBlue(in: row, family: family, direction: direction)
            let isUnder = if case .below = action { true } else { false }
            #expect(isUnder, "\(family), \(direction): \(action)")
        }
    }

    @Test(
        "An action's title, in Hindi, Tamil and Telugu, shows whole at every text size on a narrow phone",
        arguments: ScriptSample.all
    )
    func actionsScripts(sample: ScriptSample) throws {
        let ran = HeldValue<[String]>([])
        for textSize in ScriptRenderingTests.textSizes {
            try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
                CartRow(Self.detailed, quantity: .constant(1), actions: Self.appActions(ran, buyTitle: title)) {}
            }
        }
    }

    @Test(
        "With the app's actions, the row draws whole in every theme, in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func actionsDraw(family: Theme.Family, direction: LayoutDirection) throws {
        let ran = HeldValue<[String]>([])
        let row = CartRow(
            Self.detailed,
            quantity: .constant(1),
            onSaveForLater: {},
            actions: Self.appActions(ran),
            onRemove: {}
        )
        .padding(20)
        try ComponentDirection.expectDraws(row, width: 400, height: 480, family: family, direction: direction)
    }
}
