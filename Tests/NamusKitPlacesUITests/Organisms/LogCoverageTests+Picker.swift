import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting
import Testing
@testable import NamusKitPlacesUI

extension LogCoverageTests {
    @Test("The picker logs a precision changed while the location is found, and a search looked for again")
    func pickerPrecisionRace() async {
        let picker = world.picker(search: ScriptedPlaceSearch(), precision: .district)
        let started = Task { await picker.start() }
        await world.source.waitForLocationWatchers(count: 1)
        picker.precision = .exact
        world.report(Spot.home)
        await started.value
        picker.precision = .district

        let category = "places-ui.picker"
        expectEntry(.notice, category, "Precision changed to exact")
        expectEntry(.debug, category, "Dropped a location found for an earlier request")
        expectEntry(.info, category, "Finding the location at exact precision")
        expectEntry(.debug, category, "Coarsened the location already found")
        expectNothingPersonal()
        expectOnlyKnownCategories()
    }
}
