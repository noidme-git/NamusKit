import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A stored balance on an order, such as a gift card's: one toggle, the app's lines as it's on or off, the app's reason
/// it can't be used, the app updating it, what VoiceOver reads, and what it writes.
@MainActor
struct StoredBalanceRowTests {
    typealias Written = LogCoverageTests.Written

    static let reason = Text(verbatim: "Can't be used with pay on delivery")

    static func row(
        _ title: Text = Text(verbatim: "Gift card balance"),
        available: Text = Text(verbatim: "₹500 available"),
        applied: Text? = Text(verbatim: "₹200 applied"),
        remainder: Text? = Text(verbatim: "Pay ₹300 another way"),
        isOn: Binding<Bool> = .constant(false),
        reason: Text? = nil,
        isUpdating: Bool = false
    ) -> some View {
        StoredBalanceRow(
            title,
            available: available,
            applied: applied,
            remainder: remainder,
            isOn: isOn,
            unavailableReason: reason,
            isUpdating: isUpdating
        )
        .frame(width: 320)
    }

    @Test("VoiceOver reads one toggle, with the app's reason as its value while it can't be used, or \"In progress\"")
    func reading() {
        #expect(StoredBalanceRowLook.accessibility(reason: nil, isUpdating: false).value == nil)
        let unavailable = StoredBalanceRowLook.accessibility(reason: Self.reason, isUpdating: false)
        #expect(unavailable.value?.spokenEnglish == "Can't be used with pay on delivery")
        let updating = StoredBalanceRowLook.accessibility(reason: nil, isUpdating: true)
        #expect(updating.value?.spokenEnglish == "In progress")
        let applied = AppliedAccessibilityReading.values(in: Self.row(reason: Self.reason))
        #expect(applied.contains(SelectionMarkToggleLook.accessibility(isOn: false)), "one toggle")
        #expect(applied.contains(unavailable))
        let turnedOn = AppliedAccessibilityReading.values(in: Self.row(isOn: .constant(true), isUpdating: true))
        #expect(turnedOn.contains(SelectionMarkToggleLook.accessibility(isOn: true)))
        #expect(turnedOn.contains(updating))
    }

    @Test("A person's toggle is written, on or off, before the app's binding takes it; never an amount")
    func toggled() {
        let log = ComponentLog()
        let isOn = HeldValue(false)
        let toggle = StoredBalanceRowLook.isOn(isOn.binding, events: StoredBalanceRowEvents(log: log.log))
        toggle.wrappedValue = true
        toggle.wrappedValue = true
        toggle.wrappedValue = false
        #expect(!isOn.value)
        #expect(log.written == [
            Written(.info, "toggled isOn=true"),
            Written(.info, "toggled isOn=false")
        ], "a set that changes nothing writes nothing")
        #expect(log.sink.entries.allSatisfy { $0.category == StoredBalanceRowEvents.category })
    }

    @Test("It waits while the app updates it; one that can't be used takes no tap unless it's on, to be turned off")
    func takesTaps() {
        #expect(StoredBalanceRowLook.isTakingTaps(isOn: false, isUsable: true, isUpdating: false))
        #expect(StoredBalanceRowLook.isTakingTaps(isOn: true, isUsable: true, isUpdating: false))
        #expect(!StoredBalanceRowLook.isTakingTaps(isOn: false, isUsable: false, isUpdating: false))
        #expect(StoredBalanceRowLook.isTakingTaps(isOn: true, isUsable: false, isUpdating: false))
        #expect(!StoredBalanceRowLook.isTakingTaps(isOn: true, isUsable: true, isUpdating: true))
        #expect(!StoredBalanceRowLook.isTakingTaps(isOn: false, isUsable: true, isUpdating: true))
    }

    @Test("Drawn, a balance that can't be used writes so at debug, once; one that can writes nothing")
    func unavailableWritten() {
        let log = ComponentLog()
        let stage = Stage(Self.row(reason: Self.reason).log(log.log))
        stage.show(Self.row(reason: Self.reason).log(log.log))
        let own = log.sink.entries.filter { $0.category == StoredBalanceRowEvents.category }
        #expect(own.map(Written.init) == [Written(.debug, "unavailable")])
        let usable = ComponentLog()
        _ = Stage(Self.row().log(usable.log))
        #expect(usable.sink.entries.allSatisfy { $0.category != StoredBalanceRowEvents.category })
        for words in ["500", "₹", "pay on delivery", "Gift card"] {
            #expect(log.sink.entries.allSatisfy { !$0.message.contains(words) }, "\(words)")
        }
    }

    @Test("The app updating it is announced once, as it starts")
    func updatingAnnounced() {
        let heard = HeardAnnouncements()
        let english = Locale(identifier: "en")
        StoredBalanceRowLook.updatingChanged(true, locale: english, announcer: Announcer { heard.announce($0) })
        StoredBalanceRowLook.updatingChanged(false, locale: english, announcer: Announcer { heard.announce($0) })
        #expect(heard.words == ["In progress"])
    }

    /// The probes stand for the app's lines: the applied amount red, what's left to pay blue.
    @Test(
        "While on, the applied line, then what's left to pay, show under the title; while off, neither",
        arguments: [Theme.Family.solid, .outlined], ComponentDirection.directions
    )
    func linesWhileOn(family: Theme.Family, direction: LayoutDirection) throws {
        func row(isOn: Bool) -> some View {
            Self.row(
                applied: ComponentDirection.probe(ComponentDirection.red),
                remainder: ComponentDirection.probe(ComponentDirection.blue),
                isOn: .constant(isOn)
            )
        }
        let off = try ComponentDirection.draw(row(isOn: false), in: family, direction: direction)
        #expect(off.centreColumn(of: ComponentDirection.red) == nil, "\(family), \(direction)")
        #expect(off.centreColumn(of: ComponentDirection.blue) == nil, "\(family), \(direction)")
        let turnedOn = try ComponentDirection.draw(row(isOn: true), in: family, direction: direction)
        let placement = try PartPlacement.of(
            ComponentDirection.blue,
            against: ComponentDirection.red,
            in: turnedOn,
            direction: direction,
            tolerance: PartPlacement.textTolerance
        )
        #expect(placement == .below(.leading), "\(family), \(direction)")
    }

    @Test(
        "The balance available sits after the title, and under it at accessibility sizes",
        arguments: ComponentDirection.directions
    )
    func availableBesideTitle(direction: LayoutDirection) throws {
        let row = Self.row(
            ComponentDirection.probe(ComponentDirection.red),
            available: ComponentDirection.probe(ComponentDirection.blue)
        )
        let standard = try ComponentDirection.draw(row, in: .solid, direction: direction)
        let beside = try PartPlacement.of(
            ComponentDirection.blue,
            against: ComponentDirection.red,
            in: standard,
            direction: direction,
            tolerance: PartPlacement.textTolerance
        )
        #expect(beside == .after, "\(direction)")
        let large = try ComponentDirection.draw(
            row.environment(\.dynamicTypeSize, .accessibility3),
            in: .solid,
            direction: direction
        )
        let stacked = try PartPlacement.of(
            ComponentDirection.blue,
            against: ComponentDirection.red,
            in: large,
            direction: direction,
            tolerance: PartPlacement.textTolerance
        )
        #expect(stacked == .below(.leading), "\(direction)")
    }

    @Test("The app's reason shows under the row while it can't be used, and nowhere while it can")
    func reasonShown() throws {
        let probe = ComponentDirection.probe(ComponentDirection.blue)
        let unavailable = try ComponentDirection.draw(Self.row(reason: probe), in: .solid, direction: .leftToRight)
        #expect(unavailable.centreColumn(of: ComponentDirection.blue) != nil)
        let usable = try ComponentDirection.draw(Self.row(), in: .solid, direction: .leftToRight)
        #expect(usable.centreColumn(of: ComponentDirection.blue) == nil)
    }

    @Test(
        "Its lines in Hindi, Tamil and Telugu show inside a narrow phone at every text size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let words = Text(verbatim: sample.title)
        try ComponentScripts.expectInside(
            StoredBalanceRow(
                Text(verbatim: sample.label),
                available: words,
                applied: words,
                remainder: words,
                isOn: .constant(true),
                unavailableReason: words
            ),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
