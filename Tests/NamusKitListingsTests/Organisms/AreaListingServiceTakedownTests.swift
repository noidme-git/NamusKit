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

    @Test("A photo uploaded again while its file is being taken down waits for the takedown, then is published again")
    func uploadDuringTakedownStays() async throws {
        let sink = InMemoryLogSink()
        let (fixture, scripted) = await Self.fixture(failingTakedownsWith: nil, log: sink)
        let service = fixture.service
        let first = try await fixture.uploaded(1)
        await scripted.holdTakedowns()

        async let deleted: Void = service.deletePhoto(first, key: .sample("write-1"))
        #expect(await eventually { await scripted.takedownCount == 1 })
        async let again = service.upload(AreaPhotoFixture.upload(1, as: 9), key: .sample("upload-9"))
        #expect(await sink.waitForEntry { $0.message.hasPrefix(Self.waitsForAFile) } != nil)
        #expect(await fixture.published().count == 1)
        await scripted.releaseTakedowns()
        try await deleted
        let copy = try await again

        let url = try #require(copy.url)
        #expect(url == first.url)
        #expect(await fixture.host.files[url] != nil)
        #expect(await fixture.published().count == 2)
    }

    @Test("Deleting a photo whose takedown is under way waits for it, then answers as the host does")
    func deleteDuringTakedownWaits() async throws {
        let sink = InMemoryLogSink()
        let (fixture, scripted) = await Self.fixture(failingTakedownsWith: .hostRefused, log: sink)
        let service = fixture.service
        let photo = try await fixture.uploaded(1)
        await scripted.holdTakedowns()

        async let first = Self.failure { () async throws(ListingsError) in
            try await service.deletePhoto(photo, key: .sample("write-1"))
        }
        #expect(await eventually { await scripted.takedownCount == 1 })
        async let second = Self.failure { () async throws(ListingsError) in
            try await service.deletePhoto(photo, key: .sample("write-2"))
        }
        #expect(await sink.waitForEntry { $0.message.hasPrefix(Self.waitsForAFile) } != nil)
        await scripted.releaseTakedowns()

        #expect(await first == .notAllowed)
        #expect(await second == .notAllowed)
        #expect(await scripted.takedownCount == 2)
    }

    /// How the service's log line for a call waiting on another's file starts.
    static let waitsForAFile = "Waits for another call to be done with the file of the photo"

    /// A fixture whose takedowns fail with `error`, unless it's nil, and the host in front that fails and counts them,
    /// writing to `sink` when there's one.
    static func fixture(
        failingTakedownsWith error: MediaError?,
        log sink: InMemoryLogSink? = nil
    ) async -> (AreaPhotoFixture, ScriptedTakedownHost) {
        let host = InMemoryPhotoHost()
        let scripted = ScriptedTakedownHost(base: host)
        await scripted.refuseTakedowns(with: error)
        let log = sink.map { sink in Log(category: "app", sink: sink, minimumLevel: .debug) } ?? .disabled
        return (AreaPhotoFixture(host: host, photos: scripted, log: log), scripted)
    }

    /// The error `work` throws; nil when it doesn't throw.
    static func failure(_ work: () async throws(ListingsError) -> Void) async -> ListingsError? {
        do {
            try await work()
            return nil
        } catch {
            return error
        }
    }
}
