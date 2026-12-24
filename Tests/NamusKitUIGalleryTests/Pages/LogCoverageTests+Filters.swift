import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// Draws a ``FilterSheet``, which writes how many facets it offers and the count it opens with, then opens a
    /// facet in two panes, applies its choice and clears it through the seams its rail and buttons call, and returns
    /// what it writes.
    static func driveFilterSheet(_ log: Log) -> [Written] {
        let facet = FilterFacet(id: appText, title: Text(verbatim: appText), kind: .toggle)
        var selection = FilterSelection()
        selection.set(.toggledOn, for: facet)
        _ = Stage(FilterSheet([facet], selection: .constant(selection), resultCount: 4) {}.log(log))
        let events = FilterSheetEvents(log: log)
        _ = FilterSheetLook.open(appText, in: [facet], events: events)
        FilterSheetLook.apply(selection, events: events) {}
        FilterSheetLook.clearAll(&selection, facets: [facet], events: events)
        FilterSheetLook.countChanged(to: 0, events: events)
        return [
            Written(.notice, "appeared facets=1"),
            Written(.debug, "resultCount count=4"),
            Written(.info, "facetOpened index=0"),
            Written(.info, "applied facets=1"),
            Written(.info, "clearedAll"),
            Written(.debug, "resultCount count=0"),
            Written(.warning, "zeroResults")
        ]
    }

    /// Draws a ``PreferenceForm``, which writes how many facets it offers, then turns a facet's Must match on through
    /// the seam its switch calls, and returns what it writes. Saving is async, so its tests drive it, with a failure.
    static func drivePreferenceForm(_ log: Log) -> [Written] {
        let facet = FilterFacet(id: appText, title: Text(verbatim: appText), kind: .toggle)
        var mustMatch: Set<FilterFacet.ID> = []
        _ = Stage(
            PreferenceForm([facet], selection: .constant(FilterSelection()), mustMatch: .constant(mustMatch)) {}
                .log(log)
        )
        PreferenceFormLook.setMustMatch(true, facet: facet.id, in: &mustMatch, events: PreferenceFormEvents(log: log))
        return [
            Written(.notice, "appeared facets=1"),
            Written(.debug, "mustMatchToggled facet=<redacted> on=true")
        ]
    }
}
