import Foundation
import Observation
import Synchronization
import Testing
@testable import NamusKitSettingsUI

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SettingsModelChangeTests {
    let world = World()

    @Test("Every change reaches the stream, in order, with what caused it")
    func stream() async throws {
        let model = world.model()
        let changes = model.updates()
        try model.set(false, for: Keys.readReceipts)
        try model.set("dark", for: Keys.theme)
        try model.reset(Keys.theme)
        var iterator = changes.makeAsyncIterator()
        #expect(await iterator.next() == SettingChange(key: Keys.readReceipts, value: false, cause: .set))
        #expect(await iterator.next() == SettingChange(key: Keys.theme, value: "dark", cause: .set))
        #expect(await iterator.next() == SettingChange(key: Keys.theme, value: "system", cause: .reset))
    }

    @Test("A refused value, an unchanged one, and a reset of defaults make no change")
    func noChanges() async throws {
        let model = world.model()
        let changes = model.updates()
        _ = try? model.set("sepia", for: Keys.theme)
        try model.set("system", for: Keys.theme)
        model.reset()
        try model.set(true, for: Keys.typing)
        var iterator = changes.makeAsyncIterator()
        #expect(await iterator.next() == SettingChange(key: Keys.typing, value: true, cause: .set))
    }

    @Test("A reset brings a change for each setting it moves, and only those")
    func resetChanges() async throws {
        let model = world.model()
        try model.set("dark", for: Keys.theme)
        try model.set("Zebra Mum", for: Keys.safetyContact)
        let changes = model.updates()
        model.reset()
        try model.set(true, for: Keys.typing)
        var iterator = changes.makeAsyncIterator()
        #expect(await iterator.next() == SettingChange(key: Keys.theme, value: "system", cause: .reset))
        #expect(await iterator.next() == SettingChange(key: Keys.safetyContact, value: "", cause: .reset))
        #expect(await iterator.next() == SettingChange(key: Keys.typing, value: true, cause: .set))
    }

    @Test("Each stream gets every change, and a stream started later only the later ones")
    func severalStreams() async throws {
        let model = world.model()
        let early = model.updates()
        try model.set(true, for: Keys.typing)
        let late = model.updates()
        try model.set("dark", for: Keys.theme)
        var earlyIterator = early.makeAsyncIterator()
        var lateIterator = late.makeAsyncIterator()
        #expect(await earlyIterator.next()?.key == Keys.typing)
        #expect(await earlyIterator.next()?.key == Keys.theme)
        #expect(await lateIterator.next()?.key == Keys.theme)
    }

    @Test("A stream can be followed off the main actor")
    func offMainActor() async throws {
        let model = world.model()
        let changes = model.updates()
        let follower = Task.detached {
            var iterator = changes.makeAsyncIterator()
            return await iterator.next()
        }
        try model.set(true, for: Keys.typing)
        #expect(await follower.value == SettingChange(key: Keys.typing, value: true, cause: .set))
    }

    @Test("A follower that stops leaves the others following")
    func followerStops() async throws {
        let model = world.model()
        let stopping = model.updates()
        let staying = model.updates()
        let follower = Task.detached {
            for await _ in stopping {}
        }
        follower.cancel()
        await follower.value
        try model.set(true, for: Keys.typing)
        var iterator = staying.makeAsyncIterator()
        #expect(await iterator.next() == SettingChange(key: Keys.typing, value: true, cause: .set))
    }

    @Test("Streams end when the model goes away")
    func endsWithModel() async {
        var model: SettingsModel? = world.model()
        let changes = model?.updates()
        model = nil
        var iterator = changes?.makeAsyncIterator()
        #expect(await iterator?.next() == nil)
    }

    @Test("A screen that read a value is told when it changes")
    func observation() throws {
        let model = world.model()
        let changed = Flag()
        withObservationTracking {
            _ = model.isOn(Keys.typing)
        } onChange: {
            changed.raise()
        }
        try model.set(true, for: Keys.typing)
        #expect(changed.isRaised)
    }

    @Test("A screen that shows the sections is told when search or a dependency changes them")
    func observingSections() throws {
        let model = world.model()
        let searched = Flag()
        withObservationTracking {
            _ = model.sections
        } onChange: {
            searched.raise()
        }
        model.searchText = "typing"
        #expect(searched.isRaised)

        model.searchText = ""
        let hidden = Flag()
        withObservationTracking {
            _ = model.sections
        } onChange: {
            hidden.raise()
        }
        try model.set(false, for: Keys.notificationsOn)
        #expect(hidden.isRaised)
        #expect(!model.isShown(Keys.preview))
    }
}

/// Raised once something happens, from any thread.
final class Flag: Sendable {
    private let raised = Mutex(false)

    var isRaised: Bool { raised.withLock { $0 } }

    func raise() {
        raised.withLock { $0 = true }
    }
}
