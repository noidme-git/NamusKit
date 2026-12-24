import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting
import Testing
@testable import NamusKitPlacesUI

/// Every operation of this kit that changes what's shown, decides, does I/O or fails writes to the log it's given: at
/// the level docs/KITS.md sets, under the kit's categories, and never with a location, a geohash, a place's name or
/// identifier, what was typed, a recipient, a viewer or a share in the clear.
///
/// The tests name places, recipients and viewers with "zebra", search for "zebra", and check that no entry holds that
/// word, a coordinate's digits, a geohash or a share's identifier. They drive the models, so they sit with the
/// organisms.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let world = World()

    func expectEntry(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(
            world.logged(level, category, fragment),
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    /// Expects that no entry holds a location, a name, a search, an identifier in the clear, or a share's identifier.
    func expectNothingPersonal(shares: [UUID] = [], sourceLocation: SourceLocation = #_sourceLocation) {
        let secrets = Spot.giveaways() + ["place-cafe", "place-park"] + shares.map(\.uuidString)
        for entry in world.sink.entries {
            #expect(
                entry.message.localizedCaseInsensitiveContains("zebra") == false,
                "\(entry.category): \(entry.message)",
                sourceLocation: sourceLocation
            )
            for secret in secrets {
                #expect(
                    entry.message.localizedCaseInsensitiveContains(secret) == false,
                    "\(entry.category): \(entry.message)",
                    sourceLocation: sourceLocation
                )
            }
        }
    }

    func expectOnlyKnownCategories(sourceLocation: SourceLocation = #_sourceLocation) {
        let known = Set(LogCoverage.categories.values.flatMap(\.self)).union(LogCoverage.placesCategories)
        for entry in world.sink.entries {
            #expect(known.contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
        }
    }

    // MARK: The picker

    @Test("The picker logs appearing, locating, searching, results, picks and going away")
    func picker() async {
        let search = ScriptedPlaceSearch(["": [.cafe, .park, .cafe], "zebra": [.park]])
        world.report(Spot.home)
        let picker = world.picker(search: search, precision: .neighborhood)
        await picker.start()
        picker.searchText = "zebra"
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .milliseconds(300))
        #expect(await eventually { !picker.isSearching })
        picker.choosePlace(Place.park.id)
        picker.choosePlace("zebra-unknown")
        picker.chooseCurrentLocation()
        picker.precision = .district
        picker.stop()

        let category = "places-ui.picker"
        expectEntry(.notice, category, "The place picker appeared at neighborhood precision")
        expectEntry(.info, category, "Finding the location at neighborhood precision")
        expectEntry(.info, category, "Found the location")
        expectEntry(.info, category, "Searching for places nearby (location known: true)")
        expectEntry(.info, category, "Searching for places matching the typed text")
        expectEntry(.warning, category, "Left out 1 places the search listed twice")
        expectEntry(.info, category, "The search found 2 places")
        expectEntry(.info, category, "Picked place <id:")
        expectEntry(.warning, category, "Didn't pick place <id:")
        expectEntry(.info, category, "Picked the current location at neighborhood precision")
        expectEntry(.notice, category, "Precision changed to district")
        expectEntry(.debug, category, "Coarsened the location already found")
        expectEntry(.notice, category, "The place picker went away")
        expectEntry(.info, "places", "Finding the location at neighborhood precision")
        expectNothingPersonal()
        expectOnlyKnownCategories()
    }

    @Test("The picker logs permission, refusals and failures")
    func pickerFailures() async {
        let world = World(authorization: .notDetermined, answer: LocationAuthorization(access: .denied))
        let search = ScriptedPlaceSearch()
        search.setFailing(true)
        let picker = world.picker(search: search)
        await picker.start()
        await picker.requestPermission()
        picker.chooseCurrentLocation()

        let category = "places-ui.picker"
        #expect(world.logged(.debug, category, "Not finding the location: permission is notDetermined"))
        #expect(world.logged(.error, category, "The search failed: ScriptedPlaceSearch.Failure"))
        #expect(world.logged(.info, category, "Asking for location permission"))
        #expect(world.logged(.warning, category, "Didn't find the location: PlacesUIError.notAuthorized denied"))
        #expect(world.logged(.warning, category, "Didn't pick the current location: it isn't known"))
    }

    @Test("The picker logs a location that didn't come, and permission taken away")
    func pickerLocation() async {
        let picker = world.picker(search: ScriptedPlaceSearch())
        let started = Task { await picker.start() }
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .seconds(15))
        await started.value
        world.source.setAuthorization(LocationAuthorization(access: .denied))
        #expect(await eventually { picker.permission == .denied })

        let category = "places-ui.picker"
        expectEntry(.error, category, "Couldn't find the location: PlacesUIError.locationUnavailable")
        expectEntry(.notice, category, "Location permission changed to denied")
        expectEntry(.debug, category, "Permission shows as denied")
        expectNothingPersonal()
    }

    // MARK: Sharing

    @Test("Sharing logs the sheet, starts, views, extensions, stops and ends, and saving")
    func sharing() async throws {
        world.report(Spot.home)
        let model = world.sharing(recipientPolicy: SharingRecipientPolicy(maximumRecipients: 2))
        model.selectDuration(.seconds(7))
        model.selectDuration(.seconds(60 * 60))
        model.selectPrecision(.exact)
        model.toggleRecipient("zebra-chat")
        model.toggleRecipient("zebra-other")
        model.toggleRecipient("zebra-third")
        model.toggleRecipient("zebra-other")
        try await model.startSharing()
        let share = try #require(model.shares.first)
        model.noteViewed(by: "zebra-viewer", in: share.id, at: world.clock.date)
        model.noteViewed(by: "zebra-viewer", in: UUID(), at: world.clock.date)
        try await model.extendSharing(share.id, by: .seconds(15 * 60))
        await #expect(throws: PlacesUIError.durationNotOffered) {
            try await model.extendSharing(share.id, by: .seconds(1))
        }
        await model.setLowPowerMode(true)
        await model.stopSharing(share.id)
        await model.stopSharing(share.id)
        await model.stopSharingAll()

        let category = "places-ui.sharing"
        expectEntry(.warning, category, "Didn't choose a duration the sheet doesn't offer: PlacesUIError.duration")
        expectEntry(.debug, category, "Chose to share for 3600.0 seconds")
        expectEntry(.notice, category, "Chose exact precision for the next share")
        expectEntry(.debug, category, "Chose <id:")
        expectEntry(.warning, category, "Didn't choose <id:")
        expectEntry(.debug, category, "off the recipients")
        expectEntry(.info, category, "Starting 1 shares for 3600.0 seconds at exact precision")
        expectEntry(.info, category, "started")
        expectEntry(.debug, category, "Handed location update 0 of share <id:")
        expectEntry(.debug, category, "Saved 1 shares")
        expectEntry(.debug, category, "viewed share <id:")
        expectEntry(.warning, category, "Dropped a view of share <id:")
        expectEntry(.info, category, "Extending share <id:")
        expectEntry(.debug, category, "Held back update 1 of share <id:")
        expectEntry(.debug, category, "Dropped the held end of share <id:")
        expectEntry(.info, category, "Extended share <id:")
        expectEntry(.warning, category, "Didn't extend share <id:")
        expectEntry(.notice, category, "Low Power Mode is on")
        expectEntry(.info, category, "Stopping share <id:")
        expectEntry(.info, category, "ended: stopped")
        expectEntry(.debug, category, "No shares on to keep: removed the saved ones")
        expectEntry(.debug, category, "it isn't on")
        expectEntry(.debug, category, "No shares to stop")
        expectEntry(.info, "places.sharing", "Starting a share")
        expectNothingPersonal(shares: [share.id])
        expectOnlyKnownCategories()
    }

    @Test("Sharing logs refusals, failures, held ends sent, Low Power Mode stops and relaunches")
    func sharingFailures() async throws {
        world.report(Spot.home)
        let model = world.sharing(stopPolicy: SharingStopPolicy(stopsInLowPowerMode: true, endedShareLifetime: .zero))
        await #expect(throws: PlacesUIError.noRecipients) { try await model.startSharing() }
        world.sender.fail(for: "zebra-failing")
        model.toggleRecipient("zebra-failing")
        await #expect(throws: PlacesUIError.sendFailed) { try await model.startSharing() }
        model.toggleRecipient("zebra-chat")
        try await model.startSharing()
        let share = try #require(model.shares.first)
        world.sender.failLocations(fromSequence: 2)
        await #expect(throws: PlacesUIError.sendFailed) {
            try await model.extendSharing(share.id, by: .seconds(15 * 60))
        }
        model.toggleRecipient("zebra-chat")
        try await model.startSharing()
        await model.setLowPowerMode(true)
        let restored = world.sharing()
        await restored.restore()
        await restored.restore()

        let category = "places-ui.sharing"
        expectEntry(.warning, category, "Didn't start sharing: PlacesUIError.noRecipients")
        expectEntry(.warning, category, "Couldn't hand location update 0 of share <id:")
        expectEntry(.error, category, "couldn't start: PlacesUIError.sendFailed")
        expectEntry(.error, category, "Couldn't extend share <id:")
        expectEntry(.notice, category, "Sending the held end of share <id:")
        expectEntry(.info, category, "ended: failed (PlacesUIError.sendFailed)")
        expectEntry(.notice, category, "Stopping 1 shares for Low Power Mode")
        expectEntry(.info, category, "ended: lowPowerMode")
        expectEntry(.debug, category, "No saved shares to carry on")
        expectEntry(.debug, category, "Restored already")
        expectEntry(.debug, category, "Took ended share <id:")
        expectNothingPersonal(shares: [share.id])
        expectOnlyKnownCategories()
    }

    @Test("Sharing logs carrying shares on, and a start refused for a recipient shared with")
    func sharingRelaunch() async throws {
        let saved = SavedShare(
            id: UUID(),
            recipient: "zebra-chat",
            precision: .exact,
            startDate: world.clock.date,
            endDate: world.clock.date.addingTimeInterval(600),
            nextSequence: 3
        )
        world.store.save(try SavedShares.encode([saved]), to: "places-ui.live-shares")
        world.report(Spot.home)
        let model = world.sharing()
        await model.restore()
        model.toggleRecipient("zebra-chat")
        await #expect(throws: PlacesUIError.alreadySharing) { try await model.startSharing() }

        let category = "places-ui.sharing"
        expectEntry(.debug, category, "Read 1 saved shares")
        expectEntry(.notice, category, "Carrying on 1 shares saved before the app relaunched")
        expectEntry(.warning, category, "Didn't start a share with <id:")
        expectEntry(.debug, category, "Share <id:")
        expectNothingPersonal(shares: [saved.id])
    }

    @Test("Sharing logs Low Power Mode refusing a start, and saved shares that can't carry on")
    func sharingRestoreFailures() async throws {
        let world = World(authorization: LocationAuthorization(access: .denied))
        let saved = SavedShare(
            id: UUID(),
            recipient: "zebra-chat",
            precision: .exact,
            startDate: world.clock.date,
            endDate: world.clock.date.addingTimeInterval(600),
            nextSequence: 3
        )
        world.store.save(try SavedShares.encode([saved]), to: "places-ui.live-shares")
        let model = world.sharing(stopPolicy: SharingStopPolicy(stopsInLowPowerMode: true))
        await model.restore()
        await model.setLowPowerMode(true)
        model.toggleRecipient("zebra-other")
        await #expect(throws: PlacesUIError.lowPowerMode) { try await model.startSharing() }

        let category = "places-ui.sharing"
        let refusal = "didn't carry on after the relaunch: PlacesUIError.notAuthorized denied"
        #expect(world.logged(.warning, category, refusal))
        #expect(world.logged(.notice, category, "Sending the end of share <id:"))
        #expect(world.logged(.info, category, "ended: authorizationRevoked"))
        #expect(world.logged(.warning, category, "Didn't start sharing: PlacesUIError.lowPowerMode"))
        for entry in world.sink.entries {
            #expect(entry.message.localizedCaseInsensitiveContains("zebra") == false, "\(entry.message)")
            #expect(entry.message.contains(saved.id.uuidString) == false, "\(entry.message)")
        }
    }
}
