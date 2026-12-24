import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The frame hides an app's input's labels with SwiftUI's own `labelsHidden()`, and the kit's controls honour it: a
/// chip group, a choice group and a range slider draw no title under it, their parts keep their labels, and VoiceOver
/// still names each by its title.
extension LabelledInputTests {
    @Test("labelsHidden() hides labels as labelsVisibility reads them")
    func labelsHiddenReads() {
        let seen = SeenLabels()
        _ = Stage(LabelsProbe(seen: seen).labelsHidden())
        #expect(seen.visibilities.last == .hidden)
    }

    @Test("The frame hides an app's input's labels, and leaves a form field's own")
    func hidesAppLabels() {
        let app = SeenLabels()
        _ = Stage(LabelledInput(Text(verbatim: "Fuel")) { LabelsProbe(seen: app) })
        #expect(app.visibilities.last == .hidden)
        let own = SeenLabels()
        _ = Stage(LabelledInput(
            Text(verbatim: "Name"),
            help: nil,
            error: nil,
            isRequired: false,
            naming: nil,
            count: 0,
            limit: nil
        ) {
            LabelsProbe(seen: own)
        })
        #expect(own.visibilities.last == .automatic)
    }

    @Test("A title shows under every labels' visibility but hidden")
    func showsTitle() {
        #expect(Visibility.automatic.showsTitle)
        #expect(Visibility.visible.showsTitle)
        #expect(!Visibility.hidden.showsTitle)
    }

    @Test("A chip group's chips and accessory, and a choice group's opened row, keep their labels under a hidden title")
    func partsKeepLabels() {
        let chips = SeenLabels()
        _ = Stage(
            ChipGroup(Text(verbatim: "Fuel"), options: Self.fuels, selection: .constant(nil)) {
                LabelsProbe(seen: chips)
            }
            .labelsHidden()
        )
        #expect(chips.visibilities.last == .automatic)
        let row = SeenLabels()
        _ = Stage(
            ChoiceGroup(Text(verbatim: "Fuel"), options: Self.fuels, selection: .constant("Petrol")) { option in
                option.title
            }
            .expandedContent { _ in LabelsProbe(seen: row) }
            .labelsHidden()
        )
        #expect(row.visibilities.last == .automatic)
    }

    /// Whether `view`'s title, drawn as the red probe, shows.
    private func titleDrawn(_ view: some View) throws -> Bool {
        try ComponentDirection.centre(
            of: ComponentDirection.red,
            in: view.frame(width: 360),
            family: .solid,
            direction: .leftToRight
        ) != nil
    }

    @Test("Under labelsHidden(), a chip group, a choice group and a range slider draw no title")
    func titlesHidden() throws {
        let title = ComponentDirection.probe(ComponentDirection.red)
        let chips = ChipGroup(title, options: Self.fuels, selection: .constant(Set<String>()), limit: 2)
        #expect(try titleDrawn(chips))
        #expect(try !titleDrawn(chips.labelsHidden()))
        let rows = ChoiceGroup(title, options: Self.fuels, selection: .constant(nil)) { $0.title }
        #expect(try titleDrawn(rows))
        #expect(try !titleDrawn(rows.labelsHidden()))
        let slider = RangeSlider(title, value: .constant(5), in: 0...10, format: .number)
        #expect(try titleDrawn(slider))
        #expect(try !titleDrawn(slider.labelsHidden()))
    }

    @Test("Under labelsHidden(), VoiceOver still names a chip group and a choice group by their titles")
    func titlesNamed() {
        let title = Text(verbatim: "Fuel")
        let chips = AppliedAccessibilityReading.values(
            in: ChipGroup(title, options: Self.fuels, selection: .constant(nil)).labelsHidden().frame(width: 360)
        )
        #expect(chips.contains(ChipGroupLook.accessibility(title: title)))
        let rows = AppliedAccessibilityReading.values(
            in: ChoiceGroup(title, options: Self.fuels, selection: .constant(nil)) { $0.title }
                .labelsHidden()
                .frame(width: 360)
        )
        #expect(rows.contains(ChoiceGroupLook.accessibility(title: title)))
    }
}
