import Foundation
import NamusKitCore
import Testing
@testable import NamusKitSettingsUI

/// A kit follows the settings it declared through NamusKitCore's `SettingsReader`, which the app gives it as the
/// settings model: the value now, then each value it changes to, whatever changed it.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SettingsReaderTests {
    let world = World()

    @Test("A kit gets its setting's value now, then each value it changes to, in order, and only its own")
    func follows() async throws {
        let model = world.model()
        let reader: any SettingsReader = model
        let values = await reader.values(for: Keys.typing)
        try model.set(true, for: Keys.typing)
        try model.set("dark", for: Keys.theme)
        try model.importValues(from: Data(#"{"format":1,"values":{"privacy.typing":false}}"#.utf8))
        try world.storeValue(true, for: Keys.typing)
        model.load()
        model.reset()
        var iterator = values.makeAsyncIterator()
        #expect(await iterator.next() == false)
        #expect(await iterator.next() == true)
        #expect(await iterator.next() == false)
        #expect(await iterator.next() == true)
        #expect(await iterator.next() == false)
    }

    @Test("A kit that starts following late starts from the value now: the person's, as stored or set since")
    func startsFromTheValueNow() async throws {
        try world.storeValue("light", for: Keys.theme)
        let model = world.model()
        let reader: any SettingsReader = model
        var stored = await reader.values(for: Keys.theme).makeAsyncIterator()
        try model.set(1.5, for: Keys.textSize)
        var set = await reader.values(for: Keys.textSize).makeAsyncIterator()
        #expect(await stored.next() == "light")
        #expect(await set.next() == 1.5)
    }

    @Test("A key no section has, or a setting that holds no value, ends at once")
    func endsAtOnceWithoutAValue() async {
        let reader: any SettingsReader = world.model()
        var unknown = await reader.values(for: "nobody.has-this").makeAsyncIterator()
        var link = await reader.values(for: Keys.help).makeAsyncIterator()
        var info = await reader.values(for: Keys.version).makeAsyncIterator()
        #expect(await unknown.next() == nil)
        #expect(await link.next() == nil)
        #expect(await info.next() == nil)
    }

    @Test("A kit follows from off the main actor")
    func offMainActor() async throws {
        let model = world.model()
        let reader: any SettingsReader = model
        let values = await Task.detached { await reader.values(for: Keys.typing) }.value
        try model.set(true, for: Keys.typing)
        let followed = await Task.detached {
            var iterator = values.makeAsyncIterator()
            return [await iterator.next(), await iterator.next()]
        }.value
        #expect(followed == [false, true])
    }

    @Test("A kit that stops following leaves the others following")
    func followerStops() async throws {
        let model = world.model()
        let stopping = model.values(for: Keys.typing)
        let staying = model.values(for: Keys.typing)
        let follower = Task.detached {
            for await _ in stopping {}
        }
        follower.cancel()
        await follower.value
        try model.set(true, for: Keys.typing)
        var iterator = staying.makeAsyncIterator()
        #expect(await iterator.next() == false)
        #expect(await iterator.next() == true)
    }

    @Test("Following ends when the model goes away, after the values it already gave")
    func endsWithModel() async throws {
        var model: SettingsModel? = world.model()
        let values = model?.values(for: Keys.typing)
        try model?.set(true, for: Keys.typing)
        model = nil
        var iterator = values?.makeAsyncIterator()
        #expect(await iterator?.next() == false)
        #expect(await iterator?.next() == true)
        #expect(await iterator?.next() == nil)
    }
}
