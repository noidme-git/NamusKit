import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitMedia
import Testing

/// A marketplace of area posts taking its photos off the host: a takedown the host fails is tried again at growing
/// intervals, and given up once the host has refused it five times.
@Suite(.timeLimit(.minutes(1)))
struct AreaListingServiceTakedownTests {
    @Test("A takedown the host refuses is tried again only once its wait is over: a minute, then twice as long")
    func refusedTakedownWaits() async throws {
        let (fixture, scripted) = await Self.fixture(failingTakedownsWith: .hostRefused)
        let photo = try await fixture.uploaded(1)
        await #expect(throws: ListingsError.notAllowed) {
            try await fixture.service.deletePhoto(photo, key: .sample("write-1"))
        }

        _ = try await fixture.uploaded(2)
        #expect(await scripted.takedownCount == 1)

        fixture.clock.advance(by: .seconds(60))
        _ = try await fixture.uploaded(3)
        #expect(await scripted.takedownCount == 2)

        fixture.clock.advance(by: .seconds(60))
        _ = try await fixture.uploaded(4)
        #expect(await scripted.takedownCount == 2)

        fixture.clock.advance(by: .seconds(60))
        _ = try await fixture.uploaded(5)
        #expect(await scripted.takedownCount == 3)
    }

    @Test("A takedown the host refuses five times is given up: its copy is forgotten, and no later call tries it")
    func takedownRefusedFiveTimesIsGivenUp() async throws {
        let (fixture, scripted) = await Self.fixture(failingTakedownsWith: .hostRefused)
        let photo = try await fixture.uploaded(1)
        await #expect(throws: ListingsError.notAllowed) {
            try await fixture.service.deletePhoto(photo, key: .sample("write-1"))
        }

        for number in 2...7 {
            fixture.clock.advance(by: .seconds(86_400))
            _ = try await fixture.uploaded(number)
        }
        #expect(await scripted.takedownCount == 5)

        try await fixture.relaunched().deletePhoto(photo, key: .sample("write-2"))
        #expect(await scripted.takedownCount == 5)
    }

    @Test("A takedown that fails while the host is out of reach keeps waiting, however often, until the host takes it")
    func unreachableHostKeepsTheTakedown() async throws {
        let (fixture, scripted) = await Self.fixture(failingTakedownsWith: .hostUnavailable)
        let photo = try await fixture.uploaded(1)
        let url = try #require(photo.url)
        await #expect(throws: ListingsError.networkUnavailable) {
            try await fixture.service.deletePhoto(photo, key: .sample("write-1"))
        }
        for number in 2...7 {
            fixture.clock.advance(by: .seconds(86_400))
            _ = try await fixture.uploaded(number)
        }
        await scripted.refuseTakedowns(with: nil)

        fixture.clock.advance(by: .seconds(86_400))
        _ = try await fixture.uploaded(8)

        #expect(await fixture.host.files[url] == nil)
    }

    /// A fixture whose takedowns fail with `error`, and the host in front that fails and counts them.
    static func fixture(failingTakedownsWith error: MediaError) async -> (AreaPhotoFixture, ScriptedTakedownHost) {
        let host = InMemoryPhotoHost()
        let scripted = ScriptedTakedownHost(base: host)
        await scripted.refuseTakedowns(with: error)
        return (AreaPhotoFixture(host: host, photos: scripted), scripted)
    }
}
