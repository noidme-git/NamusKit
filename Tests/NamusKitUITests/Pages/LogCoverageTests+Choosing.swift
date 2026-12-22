import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    // MARK: - Driving the choosing, facts, prices and filters, as ``drive(_:into:)`` asks

    /// One of the options the choice group's drive offers: an identifier, and whether it's full.
    private struct Slot: Identifiable {
        let id: String
        var isFull = false
    }

    /// Draws a ``ChoiceGroup`` with a disabled row, changes its selection as the app would, then chooses a row through
    /// the seam its rows call, then draws one whose chosen row opens content under itself, and returns what it writes.
    static func driveChoiceGroup(_ log: Log) -> [Written] {
        let slots = [Slot(id: appText), Slot(id: "b"), Slot(id: "c", isFull: true)]
        func group(_ chosen: String?) -> some View {
            ChoiceGroup(appText, options: slots, selection: .constant(chosen)) { _ in
                Text(verbatim: appText)
            } disabledReason: { slot in
                slot.isFull ? Text(verbatim: appText) : nil
            }
            .log(log)
        }
        let stage = Stage(group(appText))
        stage.show(group("b"))
        let chosen = HeldValue<String?>("b")
        ChoiceGroupLook.choose(
            appText,
            at: 0,
            selection: .single(chosen.binding),
            options: slots.map { ChoiceGroupOption(id: $0.id, isEnabled: !$0.isFull) },
            events: ChoiceGroupEvents(log: log)
        )
        let several = HeldValue<Set<String>>([appText])
        ChoiceGroupLook.choose(
            appText,
            at: 0,
            selection: .multiple(several.binding, limit: nil),
            options: slots.map { ChoiceGroupOption(id: $0.id, isEnabled: !$0.isFull) },
            events: ChoiceGroupEvents(log: log)
        )
        _ = Stage(
            ChoiceGroup(appText, options: slots, selection: .constant("b")) { _ in
                Text(verbatim: appText)
            }
            .expandedContent { slot in
                slot.id == "b" ? Text(verbatim: appText) : nil
            }
            .log(log)
        )
        return [
            Written(.debug, "disabledShown index=2"),
            Written(.debug, "selection id=<redacted>"),
            Written(.info, "chosen index=0"),
            Written(.info, "cleared index=0"),
            Written(.debug, "expanded index=1")
        ]
    }

    /// Draws a collapsed ``FactList``, then shows all its facts through the seam its header's button calls.
    static func driveFactList(_ log: Log) -> [Written] {
        let facts = (0..<3).map { index in
            Fact(id: "\(index)", label: Text(verbatim: appText), value: .shown(Text(verbatim: appText)))
        }
        _ = Stage(FactList(appText, facts: facts, collapsedCount: 1).log(log))
        // Lines alone write as facts do: nothing until a person shows all, and never a line.
        _ = Stage(FactList(appText, lines: [Text(verbatim: appText)], collapsedCount: 0).log(log))
        let isShowingAll = HeldValue(false)
        FactListLook.showAll(
            isShowingAll.binding,
            revealing: 2,
            motion: ResolvedTheme(theme: .solid, settings: .standard).motion,
            events: FactListEvents(log: log)
        )
        return [Written(.info, "showAll"), Written(.debug, "revealed count=2")]
    }

    /// Draws a ``PriceBreakdown``, changes its lines, hides its details through the seam its button calls, then takes
    /// it away.
    static func drivePriceBreakdown(_ log: Log) -> [Written] {
        func breakdown(_ count: Int, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                PriceBreakdown(
                    lines: (0..<count).map { Fact(id: "\($0)", label: Text(verbatim: appText), value: .concealed) },
                    total: Price(amount: 1_240, currencyCode: "INR")
                )
            }
            .log(log)
        }
        let stage = Stage(breakdown(2))
        stage.show(breakdown(3))
        let isExpanded = HeldValue(true)
        PriceBreakdownLook.toggleDetails(
            isExpanded.binding,
            motion: ResolvedTheme(theme: .solid, settings: .standard).motion,
            events: PriceBreakdownEvents(log: log)
        )
        stage.show(breakdown(3, isShown: false))
        return [
            Written(.debug, "shown lines=2"),
            Written(.debug, "changed lines=3"),
            Written(.info, "detailsToggled isExpanded=false"),
            Written(.debug, "disappeared")
        ]
    }

    /// Draws a ``RatingBreakdown``, then starts a review through the seam its button calls.
    static func driveRatingBreakdown(_ log: Log) -> [Written] {
        let summary = RatingSummary(average: 4, count: 3, distribution: [5: 1, 4: 1, 3: 1])
        _ = Stage(RatingBreakdown(summary, selection: .constant(5)) {}.log(log))
        RatingBreakdownLook.write(events: RatingBreakdownEvents(log: log)) {}
        return [Written(.info, "writeTapped")]
    }

    /// Draws a ``SwatchPicker``, changes its choice to an unavailable swatch as the app would, then chooses one and
    /// shows all through the seams its buttons call.
    static func driveSwatchPicker(_ log: Log) -> [Written] {
        let options = [
            SwatchPicker.Option(id: appText, name: Text(verbatim: appText), fill: .color(.blue)),
            SwatchPicker.Option(id: "b", name: Text(verbatim: appText), fill: .color(.green), isAvailable: false)
        ]
        func picker(_ chosen: String?) -> some View {
            SwatchPicker(appText, options: options, selection: .constant(chosen)).log(log)
        }
        let stage = Stage(picker(appText))
        stage.show(picker("b"))
        let chosen = HeldValue<String?>("b")
        SwatchPickerLook.choose(options[0], at: 0, selection: chosen.binding, events: SwatchPickerEvents(log: log))
        let isShowingAll = HeldValue(false)
        SwatchPickerLook.showAll(
            isShowingAll.binding,
            motion: ResolvedTheme(theme: .solid, settings: .standard).motion,
            events: SwatchPickerEvents(log: log)
        )
        return [
            Written(.debug, "selection index=1"),
            Written(.debug, "unavailableChosen index=1"),
            Written(.info, "chosen index=0"),
            Written(.info, "showAll")
        ]
    }

    /// Draws a ``FilterBar`` with filters applied, then removes a token, clears all and opens the filters through
    /// the seams its buttons call.
    static func driveFilterBar(_ log: Log) -> [Written] {
        let facet = FilterFacet(id: appText, title: Text(verbatim: appText), kind: .options([
            FilterFacet.Option(id: appText, title: Text(verbatim: appText)),
            FilterFacet.Option(id: "b", title: Text(verbatim: appText))
        ], allowsMultiple: true))
        var filters = FilterSelection()
        filters.set(.options([appText, "b"]), for: facet)
        _ = Stage(FilterBar(selection: .constant(filters), facets: [facet]) {}.log(log))
        let selection = HeldValue(filters)
        let events = FilterBarEvents(log: log)
        let tokens = FilterBarLook.tokens(filters, facets: [facet])
        FilterBarLook.remove(tokens[1], at: 1, from: selection.binding, facets: [facet], events: events)
        FilterBarLook.clearAll(selection.binding, events: events)
        FilterBarLook.showFilters(events: events) {}
        return [
            Written(.debug, "appliedCount count=1"),
            Written(.info, "tokenRemoved index=1"),
            Written(.info, "clearedAll count=1"),
            Written(.info, "filtersOpened")
        ]
    }

    /// Draws a searchable ``FacetSection`` whose choice the app changes, clears it through the seam its Clear calls,
    /// turns a toggle facet's switch through the binding it's given, then shows and closes the long list its row
    /// pushes.
    static func driveFacetSection(_ log: Log) -> [Written] {
        let options = [
            FilterFacet.Option(id: appText, title: Text(verbatim: appText)),
            FilterFacet.Option(id: "b", title: Text(verbatim: appText))
        ]
        let facet = FilterFacet(
            id: appText,
            title: Text(verbatim: appText),
            kind: .options(options, allowsMultiple: true, isSearchable: true)
        )
        var filters = FilterSelection()
        filters.set(.options([appText]), for: facet)
        func section(_ selection: FilterSelection) -> some View {
            FacetSection(facet, selection: .constant(selection)).log(log)
        }
        let stage = Stage(section(FilterSelection()))
        stage.show(section(filters))
        let selection = HeldValue(filters)
        FacetSectionLook.clear(selection.binding, facet: facet, events: FacetSectionEvents(log: log))
        let toggle = FilterFacet(id: appText, title: Text(verbatim: appText), kind: .toggle)
        let isOn = FacetSectionLook.isOn(selection.binding, facet: toggle, events: FacetSectionEvents(log: log))
        isOn.wrappedValue = true
        func list(isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                FacetOptionList(facet: facet, options: options, allowsMultiple: true, selection: selection.binding)
            }
            .log(log)
        }
        let lists = Stage(list(isShown: true))
        lists.show(list(isShown: false))
        return [
            Written(.debug, "changed facet=<redacted>"),
            Written(.info, "cleared facet=<redacted>"),
            Written(.info, "toggled facet=<redacted> isOn=true"),
            Written(.notice, "listShown facet=<redacted>"),
            Written(.notice, "listDismissed facet=<redacted>")
        ]
    }

    /// Draws a ``BundlePicker`` titled with the app's text, whose item and suggestion are identified and named with it,
    /// then puts the suggestion in the bundle and adds it, through the seams its rows and button call, and returns what
    /// it writes.
    static func driveBundlePicker(_ log: Log) -> [Written] {
        let item = ProductSummary(
            id: appText,
            title: Text(verbatim: appText),
            price: Price(amount: 1_000, currencyCode: "INR"),
            isSponsored: false
        )
        let suggestion = ProductSummary(
            id: appText + "-2",
            title: Text(verbatim: appText),
            price: Price(amount: 500, currencyCode: "INR"),
            isSponsored: false
        )
        let chosen = HeldValue<Set<ProductSummary.ID>>([])
        _ = Stage(
            BundlePicker(
                Text(verbatim: appText),
                item: item,
                suggestions: [suggestion],
                chosen: chosen.binding,
                total: Text(verbatim: appText),
                actionTitle: Text(verbatim: appText)
            ) {}
            .frame(width: 360)
            .log(log)
        )
        let events = BundlePickerEvents(log: log)
        let items = [item, suggestion]
        BundlePickerLook.toggle(suggestion.id, isOn: true, in: items, chosen: chosen.binding, events: events)
        var work = BundlePickerWork()
        _ = BundlePickerLook.add(
            work: &work,
            count: BundlePickerLook.count(of: items, chosen: chosen.value),
            events: events
        )
        return [Written(.info, "toggled index=1 isOn=true"), Written(.info, "addTapped count=2")]
    }
}
