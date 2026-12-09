import Foundation
import NamusKitCore
import Testing
@testable import NamusKitAPI

/// What the middleware logs when a request is cancelled while it waits, and how refused requests share a renewal,
/// driven on the middleware and its renewals themselves, whose credentials the tests hold back at gates.
extension LogCoverageTests {
    /// A request for a path that names "alice".
    static let request = URLRequest(url: URL(string: "https://api.example.com/people/alice") ?? URL(filePath: "/"))

    @Test func aCancelledRequestStopsWaitingForACredentialOrASignature() async throws {
        let cancelledCredential = AuthorizationMiddleware(credential: { throw CancellationError() }, log: log)
        let gate = Gate()
        let renewing = AuthorizationMiddleware(
            credential: { "s3cr3t-alice" },
            renew: {
                try await gate.wait()
                return "s3cr3t-alice-renewed"
            },
            log: log
        )
        let renewal = try #require(renewing.renewal)
        let cancelledSigning = SigningMiddleware(sign: { _ in throw CancellationError() }, log: log)

        await #expect(throws: APIError.self) {
            try await cancelledCredential.intercept(Self.request) { _ in (Data(), makeResponse(401)) }
        }
        let waiting = Task {
            try await renewing.intercept(Self.request) { _ in (Data(), makeResponse(401)) }
        }
        await renewal.waitForWaiters(1)
        waiting.cancel()
        await #expect(throws: APIError.self) { try await waiting.value }
        gate.open()
        await #expect(throws: APIError.self) {
            try await cancelledSigning.intercept(Self.request) { _ in (Data(), makeResponse(200)) }
        }

        let category = "api.authorization"
        expectEntry(.debug, category, "Stopped waiting for the credential in use: the request was cancelled")
        expectEntry(.debug, category, "A cancelled request stopped waiting for the renewal; it goes on")
        expectEntry(.debug, category, "Stopped waiting for a newer credential: the request was cancelled")
        expectEntry(.debug, "api.signing", "Stopped signing: the request was cancelled")
        expectNothingPersonal()
    }

    @Test func requestsRefusedTogetherWaitForTheRenewalRunningNow() async throws {
        let readGate = Gate()
        let renewGate = Gate()
        let reads = Counter()
        let heldReads = Recorder<Int>()
        let renewal = CredentialRenewal(
            current: {
                // The first read of the credential in use is held, as a slow keychain might hold it.
                if reads.increment() == 1 {
                    heldReads.append(1)
                    try await readGate.wait()
                }
                return "s3cr3t-alice"
            },
            renew: {
                try await renewGate.wait()
                return "s3cr3t-alice-renewed"
            },
            log: authorizationLog
        )

        // The first request reads the credential in use, held; meanwhile a second one starts the renewal.
        let reading = Task { try await renewal.credential(replacing: "s3cr3t-alice") }
        await heldReads.waitForCount(1)
        let renewing = Task { try await renewal.credential(replacing: "s3cr3t-alice") }
        await renewal.waitForWaiters(1)
        // Once its read ends, the first finds the renewal running; a third request finds it running from the start.
        readGate.open()
        await renewal.waitForWaiters(2)
        let late = Task { try await renewal.credential(replacing: "s3cr3t-alice") }
        await renewal.waitForWaiters(3)
        renewGate.open()
        for request in [reading, renewing, late] {
            #expect(try await request.value == "s3cr3t-alice-renewed")
        }

        #expect(entries(saying: "Waiting for the renewal running now").map(\.level) == [.debug, .debug])
        expectEntry(.info, "api.authorization", "Renewing the credential")
        expectEntry(.info, "api.authorization", "Renewed the credential, for 3 waiting request(s)")
        expectNothingPersonal()
    }

    @Test func aRequestUsesARenewalThatFinishedMeanwhileOrACredentialThatChanged() async throws {
        let readGate = Gate()
        let reads = Counter()
        let heldReads = Recorder<Int>()
        let renewal = CredentialRenewal(
            current: {
                if reads.increment() == 1 {
                    heldReads.append(1)
                    try await readGate.wait()
                }
                return "s3cr3t-alice"
            },
            renew: { "s3cr3t-alice-renewed" },
            log: authorizationLog
        )

        // The first request's read of the credential in use is held while a second request renews it to the end.
        let reading = Task { try await renewal.credential(replacing: "s3cr3t-alice") }
        await heldReads.waitForCount(1)
        #expect(try await renewal.credential(replacing: "s3cr3t-alice") == "s3cr3t-alice-renewed")
        readGate.open()
        #expect(try await reading.value == "s3cr3t-alice-renewed")
        // A request sent with an older credential than the one in use is sent again with that one, without renewing.
        #expect(try await renewal.credential(replacing: "s3cr3t-alice-older") == "s3cr3t-alice")

        let category = "api.authorization"
        expectEntry(.debug, category, "A renewal finished meanwhile: using what it gave")
        expectEntry(.debug, category, "The credential changed since the request was sent: using the one in use")
        #expect(entries(saying: "Renewing the credential").count == 1)
        expectNothingPersonal()
    }
}

// MARK: - Helpers

extension LogCoverageTests {
    /// The log an authorization middleware gives its renewals: under its category.
    var authorizationLog: Log {
        var log = self.log
        log.category = "api.authorization"
        return log
    }

    /// The entries whose message holds `fragment`, in the order they were written.
    func entries(saying fragment: String) -> [LogEntry] {
        sink.entries.filter { $0.message.contains(fragment) }
    }
}
