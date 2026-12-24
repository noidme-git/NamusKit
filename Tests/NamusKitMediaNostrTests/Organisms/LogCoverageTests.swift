import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitMedia
import NamusKitMediaNostr
import NamusKitNostr
import NamusKitTesting
import Testing

/// What a Blossom photo host logs under "media-nostr": each photo it publishes and takes down, the files a server keeps
/// already, and what fails, at the level docs/KITS.md sets, with sizes, counts and errors only, never a file's hash,
/// its address or a server.
///
/// The tests drive the host against Blossom servers in memory, so they sit with the organisms. Its client logs under
/// its own categories, which NamusKitNostr's coverage checks, so it's given no log here.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let signer = FakeSigner(PrivateKey(testSeed: "seller"))

    /// The log the host is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    func makeHost(_ server: FakeBlossomServer, signer: some NostrSigner) -> BlossomPhotoHost {
        let client = BlossomClient(
            servers: [server.baseURL], route: server.stub.makeRoute(), retryPolicy: .never, timeout: nil,
            clock: ImmediateClock()
        )
        return BlossomPhotoHost(client: client, servers: [server.baseURL], signer: signer, log: log)
    }

    @Test func aHostLogsWhatItPublishesAndWhatFails() async throws {
        let server = FakeBlossomServer(keeping: [BlossomPhotoHostTests.thumbnailHash])
        let host = makeHost(server, signer: signer)
        let refusing = FakeBlossomServer(responses: [.status(404), .status(413)])
        let unsigned = FakeBlossomServer()

        _ = try await host.publish(BlossomPhotoHostTests.photo())
        _ = try? await host.publish(BlossomPhotoHostTests.photo(metadata: .removeLocation))
        _ = try? await makeHost(refusing, signer: signer).publish(BlossomPhotoHostTests.photo())
        _ = try? await makeHost(unsigned, signer: FakeSigner(PrivateKey(testSeed: "seller"), fallback: .refusal))
            .publish(BlossomPhotoHostTests.photo())

        expectEntry(.debug, "A server keeps a file of 9 bytes already: not sending it again")
        expectEntry(.info, "Published a photo of 5 bytes and 1 thumbnail(s) on 1 server(s)")
        expectEntry(.error, "Couldn't publish a photo: MediaError.metadataNotRemoved")
        expectEntry(.warning, "Couldn't publish a photo: MediaError.tooLarge")
        expectEntry(.error, "Couldn't publish a photo: MediaError.unauthorized")
        expectNothingShown(on: [server, refusing, unsigned])
    }

    @Test func aHostLogsWhatItTakesDownAndWhatFails() async throws {
        let server = FakeBlossomServer(keeping: [BlossomPhotoHostTests.imageHash, BlossomPhotoHostTests.thumbnailHash])
        let limited = FakeBlossomServer(responses: [.status(429, headers: ["Retry-After": "30"])])
        let origin = FakeBlossomServer()
        let hosted = try await makeHost(origin, signer: signer).publish(BlossomPhotoHostTests.photo())

        try await makeHost(server, signer: signer).remove(hosted)
        _ = try? await makeHost(limited, signer: signer).remove(hosted)

        expectEntry(.info, "Took down a photo and 1 thumbnail(s) from 1 server(s)")
        expectEntry(.warning, "Couldn't take down a photo: MediaError.rateLimited")
        expectNothingShown(on: [origin, server, limited])
    }

    /// Expects an entry at `level` under "media-nostr" whose message holds `fragment`.
    func expectEntry(_ level: LogLevel, _ fragment: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == "media-nostr" && entry.message.contains(fragment)
        }
        #expect(found, "No \(String(describing: level)) entry says \"\(fragment)\"", sourceLocation: sourceLocation)
    }

    /// Expects every entry to be under "media-nostr", and none to show a server's host, an address or a hash: a run of
    /// eight or more hex digits with a letter among them, which a byte count never has.
    func expectNothingShown(on servers: [FakeBlossomServer], sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        for entry in entries {
            #expect(entry.category == "media-nostr", "\(entry.category)", sourceLocation: sourceLocation)
            #expect(entry.message.contains("/") == false, "\(entry.message)", sourceLocation: sourceLocation)
            for host in servers.map(\.host) {
                #expect(entry.message.contains(host) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
            let showsHash = entry.message.matches(of: /[0-9a-fA-F]{8,}/).contains { run in
                run.output.contains(where: \.isLetter)
            }
            #expect(showsHash == false, "\(entry.message)", sourceLocation: sourceLocation)
        }
    }
}
