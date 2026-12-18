import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ChoiceGroupTests {
    /// One of an app's options, as an app keeps it: an identifier, its words, and why it can't be chosen, if it can't.
    struct Method: Identifiable, Equatable {
        let id: String
        var reason: String?
    }

    static let methods = [Method(id: "upi"), Method(id: "card"), Method(id: "cash", reason: "Not for this order")]

    static func reason(_ method: Method) -> Text? {
        method.reason.map { Text(verbatim: $0) }
    }

    static func group(selection: Binding<String?>, methods: [Method] = methods) -> some View {
        ChoiceGroup(String("Pay with"), options: methods, selection: selection) { method in
            Text(verbatim: method.id)
        } disabledReason: { method in
            reason(method)
        }
        .frame(width: 280)
    }

    static func options(_ methods: [Method] = methods) -> [ChoiceGroupOption<String>] {
        methods.map { ChoiceGroupOption(id: $0.id, isEnabled: $0.reason == nil) }
    }

    @Test("Of one, a tap chooses its row and moves the choice; the chosen row stays chosen; a disabled one can't be")
    func single() {
        let log = ComponentLog()
        let events = ChoiceGroupEvents(log: log.log)
        let chosen = HeldValue<String?>("upi")
        let selection = OptionSelection.single(chosen.binding)
        let options = Self.options()
        func choose(_ id: String, at index: Int) -> OptionSelection<String>.Outcome {
            ChoiceGroupLook.choose(id, at: index, selection: selection, options: options, events: events)
        }
        #expect(choose("card", at: 1) == .changed)
        #expect(chosen.value == "card")
        #expect(choose("card", at: 1) == .unchanged)
        #expect(chosen.value == "card", "a tap on the chosen row keeps it, as a radio button does")
        #expect(choose("cash", at: 2) == .unchanged)
        #expect(chosen.value == "card")
        #expect(log.written == [LogCoverageTests.Written(.info, "chosen index=1")])
    }

    @Test("Of several, a tap chooses or clears its row; a disabled row that's chosen can be cleared, not chosen again")
    func multiple() {
        let log = ComponentLog()
        let events = ChoiceGroupEvents(log: log.log)
        let chosen = HeldValue<Set<String>>(["upi", "cash"])
        let selection = OptionSelection.multiple(chosen.binding, limit: nil)
        let options = Self.options()
        func choose(_ id: String, at index: Int) -> OptionSelection<String>.Outcome {
            ChoiceGroupLook.choose(id, at: index, selection: selection, options: options, events: events)
        }
        choose("card", at: 1)
        #expect(chosen.value == ["upi", "card", "cash"])
        choose("cash", at: 2)
        #expect(chosen.value == ["upi", "card"])
        #expect(choose("cash", at: 2) == .unchanged)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "chosen index=1"),
            LogCoverageTests.Written(.info, "cleared index=2")
        ])
        #expect(ChoiceRowLook.isTakingTaps(isEnabled: false, isSelected: true, allowsMultiple: true))
        #expect(!ChoiceRowLook.isTakingTaps(isEnabled: false, isSelected: true, allowsMultiple: false))
        #expect(!ChoiceRowLook.isTakingTaps(isEnabled: false, isSelected: false, allowsMultiple: true))
        #expect(ChoiceRowLook.isTakingTaps(isEnabled: true, isSelected: false, allowsMultiple: false))
    }

    @Test("VoiceOver reads a container named by the title, and each row as one button, selected while it's chosen")
    func words() {
        let container = ChoiceGroupLook.accessibility(title: Text(verbatim: "Pay with"))
        #expect(container.element == .container)
        #expect(AccessibilityWords(container).label == "Pay with")
        let applied = AppliedAccessibilityReading.values(in: Self.group(selection: .constant("upi")))
        #expect(applied.contains(ChoiceGroupLook.accessibility(title: Text(String("Pay with")))))
        #expect(applied.contains(ChoiceRowLook.accessibility(isSelected: true, index: 0, isTakingTaps: true)))
        #expect(applied.contains(ChoiceRowLook.accessibility(isSelected: false, index: 1, isTakingTaps: true)))
        #expect(applied.contains(ChoiceRowLook.accessibility(isSelected: false, index: 2, isTakingTaps: false)))
        #expect(applied.contains(.hidden), "the visible title, read once, as the container's name")
        #expect(ChoiceRowLook.accessibility(isSelected: true, index: 0, isTakingTaps: true).traits == .isSelected)
    }

    @Test("Activating a row, as VoiceOver's double tap does, chooses it; a disabled row offers no activation")
    func activation() throws {
        let chosen = HeldValue<String?>(nil)
        let drawn = DrawnAccessibility(Self.group(selection: chosen.binding))
        try drawn.activate { $0.activation == ViewAccessibility.ActionValue(1) }
        #expect(chosen.value == "card")
        #expect(throws: DrawnAccessibility.Missing.self) {
            try drawn.activate { $0.activation == ViewAccessibility.ActionValue(2) }
        }
    }

    @Test("A disabled row shows why under its content, offers no activation, and is written by index once shown")
    func disabledReason() throws {
        let log = ComponentLog()
        _ = Stage(Self.group(selection: .constant(nil)).log(log.log))
        #expect(log.written.contains(LogCoverageTests.Written(.debug, "disabledShown index=2")))
        #expect(!log.written.contains { $0.message.contains("Not for this order") })
        let probed = ChoiceGroup(String("Pay with"), options: Self.methods, selection: .constant(nil)) { method in
            Text(verbatim: method.id)
        } disabledReason: { method in
            method.reason.map { _ in ComponentDirection.probe(ComponentDirection.red) }
        }
        .frame(width: 280)
        let pixels = try ComponentDirection.draw(probed, in: .solid, direction: .leftToRight)
        #expect(pixels.centreColumn(of: ComponentDirection.red) != nil, "the reason is drawn, under its row")
        let drawn = DrawnAccessibility(Self.group(selection: .constant(nil)))
        #expect(throws: DrawnAccessibility.Missing.self, "of one, the disabled row can't be chosen") {
            try drawn.activate { $0.activation == ViewAccessibility.ActionValue(2) }
        }
    }

    @Test("A change of the selection is written at debug: of one, its identifier redacted; of several, how many")
    func selectionWritten() {
        let log = ComponentLog()
        let stage = Stage(Self.group(selection: .constant("upi")).log(log.log))
        stage.show(Self.group(selection: .constant("card")).log(log.log))
        let selection = log.written.filter { $0.message.hasPrefix("selection") }
        #expect(selection.count == 1)
        #expect(selection.first?.level == .debug)
        #expect(selection.first.map { LogCoverageTests.hasEntryShape($0.message) } == true)
        #expect(selection.first?.message.contains("card") == false, "the identifier is redacted")
        let several = ComponentLog()
        func group(_ chosen: Set<String>) -> some View {
            ChoiceGroup(String("Topics"), options: Self.methods, selection: .constant(chosen)) { method in
                Text(verbatim: method.id)
            }
            .log(several.log)
        }
        let multiple = Stage(group(["upi"]))
        multiple.show(group(["upi", "card"]))
        #expect(several.written == [LogCoverageTests.Written(.debug, "selection count=2")])
    }

    @Test(
        "A row's content starts at the leading edge, after its mark, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let group = ChoiceGroup(String("Pay with"), options: [Method(id: "upi")], selection: .constant("upi")) { _ in
            ComponentDirection.probe(ComponentDirection.red)
        }
        .frame(width: 280)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: group,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A title, a row and a disabled row's reason in each script show whole, wrapping at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let one = [Method(id: "upi")]
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            ChoiceGroup(title, options: one, selection: .constant(nil)) { _ in Text(verbatim: "UPI") }
        }
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            ChoiceGroup(Text(verbatim: "Pay"), options: one, selection: .constant("upi")) { _ in title }
        }
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { reason in
            ChoiceGroup(Text(verbatim: "Pay"), options: one, selection: .constant(nil)) { _ in
                Text(verbatim: "UPI")
            } disabledReason: { _ in
                reason
            }
        }
    }

    /// An accessory as the tests see it: red while it's enabled, blue once something around it disables it.
    private struct EnabledProbe: View {
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            ComponentDirection.probe(isEnabled ? ComponentDirection.red : ComponentDirection.blue)
        }
    }

    @Test(
        "A row's accessory comes after its content, outside the button, in every theme and both directions",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func accessoryFollows(family: Theme.Family, direction: LayoutDirection) throws {
        let group = ChoiceGroup(String("Pay with"), options: [Method(id: "upi")], selection: .constant("upi")) { _ in
            ComponentDirection.probe(ComponentDirection.red)
        }
        .rowAccessory { _ in
            ComponentDirection.probe(ComponentDirection.blue)
        }
        .frame(width: 280)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: group,
            family: family,
            direction: direction
        )
    }

    /// An address that can't be delivered to can still be edited: its row's Edit sits outside the button the row
    /// disables and dims.
    @Test("A row that can't be chosen leaves its accessory enabled and at full strength")
    func accessoryOutsideButton() throws {
        let group = ChoiceGroup(String("Pay with"), options: Self.methods, selection: .constant(nil)) { method in
            Text(verbatim: method.id)
        } disabledReason: { method in
            Self.reason(method)
        }
        .rowAccessory { method in
            if method.reason != nil {
                EnabledProbe()
            }
        }
        .frame(width: 280)
        let pixels = try ComponentDirection.draw(group, in: .solid, direction: .leftToRight)
        #expect(pixels.centreColumn(of: ComponentDirection.red) != nil, "enabled, and not dimmed with its row")
        #expect(pixels.centreColumn(of: ComponentDirection.blue) == nil, "the row's disabling doesn't reach it")
    }

    @Test("With an accessory each row is still chosen by activation, and the accessory keeps its own words")
    func accessoryWords() throws {
        let chosen = HeldValue<String?>(nil)
        let group = ChoiceGroup(String("Pay with"), options: Self.methods, selection: chosen.binding) { method in
            Text(verbatim: method.id)
        }
        .rowAccessory { _ in
            IconButton(Text(verbatim: "Edit"), systemImage: "pencil") {}
        }
        let drawn = DrawnAccessibility(group)
        let edit = IconButton(Text(verbatim: "Edit"), systemImage: "pencil") {}.accessibility
        #expect(drawn.applied.filter { $0 == edit }.count == Self.methods.count, "one Edit for each row")
        try drawn.activate { $0.activation == ViewAccessibility.ActionValue(1) }
        #expect(chosen.value == "card")
    }

    @Test("Its spacing and each row's padding come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ChoiceGroupMetrics(ChoiceGroupTokens(), in: theme)
        #expect(standard.spacing == theme.spacing.small)
        #expect(standard.padding == theme.spacing.medium)
        let custom = ChoiceGroupMetrics(ChoiceGroupTokens(spacing: 4, padding: 10), in: theme)
        #expect(custom.spacing == TokenSafety.length((4 * theme.density.scale).rounded()))
        #expect(custom.padding == TokenSafety.length((10 * theme.density.scale).rounded()))
    }
}
