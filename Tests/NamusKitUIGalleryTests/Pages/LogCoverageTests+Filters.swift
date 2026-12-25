import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// Draws a ``FilterSheet``, which writes how many facets it offers and the count it opens with, then opens a
    /// facet in two panes, applies its choice and clears it through the seams its rail and buttons call, then takes it
    /// away, and returns what it writes. It's held until it goes: on iOS a view let go of disappears, and writes so.
    static func driveFilterSheet(_ log: Log) -> [Written] {
        let facet = FilterFacet(id: appText, title: Text(verbatim: appText), kind: .toggle)
        var selection = FilterSelection()
        selection.set(.toggledOn, for: facet)
        let shownSelection = selection
        func sheet(isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                FilterSheet([facet], selection: .constant(shownSelection), resultCount: 4) {}
            }
            .log(log)
        }
        let stage = Stage(sheet(isShown: true))
        let events = FilterSheetEvents(log: log)
        _ = FilterSheetLook.open(appText, in: [facet], events: events)
        FilterSheetLook.apply(selection, events: events) {}
        FilterSheetLook.clearAll(&selection, facets: [facet], events: events)
        FilterSheetLook.countChanged(to: 0, events: events)
        stage.show(sheet(isShown: false))
        return [
            Written(.notice, "appeared facets=1"),
            Written(.debug, "resultCount count=4"),
            Written(.info, "facetOpened index=0"),
            Written(.info, "applied facets=1"),
            Written(.info, "clearedAll"),
            Written(.debug, "resultCount count=0"),
            Written(.warning, "zeroResults"),
            Written(.notice, "disappeared")
        ]
    }

    /// Draws a ``PreferenceForm``, which writes how many facets it offers, then turns a facet's Must match on through
    /// the seam its switch calls, then takes it away, and returns what it writes. Saving is async, so its tests drive
    /// it, with a failure. It's held until it goes: on iOS a view let go of disappears, and writes so.
    static func drivePreferenceForm(_ log: Log) -> [Written] {
        let facet = FilterFacet(id: appText, title: Text(verbatim: appText), kind: .toggle)
        var mustMatch: Set<FilterFacet.ID> = []
        let shownMustMatch = mustMatch
        func form(isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                PreferenceForm(
                    [facet],
                    selection: .constant(FilterSelection()),
                    mustMatch: .constant(shownMustMatch)
                ) {}
            }
            .log(log)
        }
        let stage = Stage(form(isShown: true))
        PreferenceFormLook.setMustMatch(true, facet: facet.id, in: &mustMatch, events: PreferenceFormEvents(log: log))
        stage.show(form(isShown: false))
        return [
            Written(.notice, "appeared facets=1"),
            Written(.debug, "mustMatchToggled facet=<redacted> on=true"),
            Written(.notice, "disappeared")
        ]
    }
}
