import Foundation
import Testing
@testable import NamusKitAPI

struct RetryPolicyTests {
    /// A policy without jitter, so its waits are exact.
    let exact = RetryPolicy(maximumAttempts: 6, initialDelay: .milliseconds(500), maximumDelay: .seconds(4), jitter: 0)

    /// The device's time, far from any date the server's headers give, so a test shows which clock was read.
    let deviceNow = Date(timeIntervalSince1970: 1_800_000_000)

    static func status(_ code: Int, retryAfter: String? = nil, headers: [String: String] = [:]) -> APIError {
        var headers = headers
        headers["Retry-After"] = retryAfter
        return .unacceptableStatus(makeResponse(code, headers: headers), body: Data())
    }

    func wait(
        _ policy: RetryPolicy? = nil,
        after failure: APIError,
        attempts: Int = 1,
        isIdempotent: Bool = true
    ) -> Int64? {
        (policy ?? exact)
            .delay(afterAttempt: attempts, failure: failure, isIdempotent: isIdempotent, randomUnit: 0, now: deviceNow)
            .map(milliseconds)
    }

    // MARK: Backoff

    @Test func waitsGrowUpToTheLongest() {
        let waits = (1...5).map { milliseconds(exact.backoff(beforeRetry: $0, randomUnit: 0)) }
        #expect(waits == [500, 1_000, 2_000, 4_000, 4_000])
    }

    @Test func aHugeRetryCountStaysAtTheLongestWait() {
        #expect(milliseconds(exact.backoff(beforeRetry: 10_000, randomUnit: 0)) == 4_000)
    }

    @Test func fullJitterWaitsFromNothingUpToTheBackoff() {
        let policy = RetryPolicy(initialDelay: .seconds(1), jitter: 1)
        #expect(milliseconds(policy.backoff(beforeRetry: 1, randomUnit: 0)) == 1_000)
        #expect(milliseconds(policy.backoff(beforeRetry: 1, randomUnit: 0.25)) == 750)
        #expect(milliseconds(policy.backoff(beforeRetry: 1, randomUnit: 0.999)) == 1)
    }

    @Test func halfJitterKeepsAtLeastHalfTheBackoff() {
        let policy = RetryPolicy(initialDelay: .seconds(2), jitter: 0.5)
        #expect(milliseconds(policy.backoff(beforeRetry: 1, randomUnit: 0)) == 2_000)
        #expect(milliseconds(policy.backoff(beforeRetry: 1, randomUnit: 0.999_999)) == 1_000)
    }

    @Test func settingsOutOfRangeAreClamped() {
        // A multiplier below 1 counts as 1, and jitter above 1 as 1.
        let policy = RetryPolicy(initialDelay: .seconds(1), maximumDelay: .seconds(10), multiplier: 0.5, jitter: 3)
        #expect(milliseconds(policy.backoff(beforeRetry: 3, randomUnit: 0)) == 1_000)
        #expect(milliseconds(policy.backoff(beforeRetry: 3, randomUnit: 0.5)) == 500)
        #expect(RetryPolicy(initialDelay: .seconds(-1)).backoff(beforeRetry: 1, randomUnit: 0) == .zero)
        #expect(RetryPolicy(initialDelay: .zero).backoff(beforeRetry: 99, randomUnit: 0) == .zero)
    }

    // MARK: Attempts

    @Test func retriesStopAtTheMostAttempts() {
        let policy = RetryPolicy(maximumAttempts: 3, jitter: 0)
        #expect(wait(policy, after: Self.status(503), attempts: 2) == 1_000)
        #expect(wait(policy, after: Self.status(503), attempts: 3) == nil)
    }

    @Test func neverMeansOneAttempt() {
        #expect(wait(.never, after: .timedOut) == nil)
        #expect(wait(RetryPolicy(maximumAttempts: 0), after: .timedOut) == nil)
    }

    // MARK: Which failures are retried

    /// Failures likely to pass, after which the server may have acted on the request.
    static let passingFailures: [APIError] = [
        status(500), status(502), status(503), status(504), .timedOut,
        .connectionFailed(URLError(.networkConnectionLost)), .connectionFailed(URLError(.badServerResponse))
    ]

    /// Failures that prove the server didn't act on the request.
    static let failuresBeforeTheServerActed: [APIError] = [
        status(408), status(429),
        .connectionFailed(URLError(.cannotFindHost)), .connectionFailed(URLError(.dnsLookupFailed)),
        .connectionFailed(URLError(.cannotConnectToHost)), .connectionFailed(URLError(.notConnectedToInternet)),
        .connectionFailed(URLError(.secureConnectionFailed))
    ]

    /// Failures that would only happen again.
    static let lastingFailures: [APIError] = [
        status(400), status(401), status(403), status(404), status(409), status(501),
        .invalidURL, .encodingFailed(TestFailure()), .credentialUnavailable(TestFailure()),
        .signingFailed(TestFailure()), .routeUnavailable, .decodingFailed(TestFailure()), .cancelled,
        .connectionFailed(URLError(.appTransportSecurityRequiresSecureConnection)),
        .connectionFailed(URLError(.serverCertificateUntrusted)), .connectionFailed(URLError(.dataNotAllowed))
    ]

    @Test(arguments: passingFailures + failuresBeforeTheServerActed)
    func anIdempotentRequestIsRetriedAfterAFailureLikelyToPass(failure: APIError) {
        #expect(wait(after: failure, isIdempotent: true) == 500)
    }

    @Test(arguments: passingFailures)
    func aRequestThatIsntIdempotentIsntRetriedWhenTheServerMayHaveActed(failure: APIError) {
        #expect(wait(after: failure, isIdempotent: false) == nil)
    }

    @Test(arguments: failuresBeforeTheServerActed)
    func aRequestThatIsntIdempotentIsRetriedWhenTheServerCantHaveActed(failure: APIError) {
        #expect(wait(after: failure, isIdempotent: false) == 500)
    }

    @Test(arguments: lastingFailures)
    func aFailureThatWouldHappenAgainIsntRetried(failure: APIError) {
        #expect(wait(after: failure, isIdempotent: true) == nil)
    }

    @Test func theRetryableStatusesCanBeChosen() {
        let policy = RetryPolicy(jitter: 0, retryableStatusCodes: [409])
        #expect(wait(policy, after: Self.status(409)) == 500)
        #expect(wait(policy, after: Self.status(503)) == nil)
    }

    // MARK: Retry-After

    @Test func retryAfterSecondsSetTheShortestWait() {
        #expect(wait(after: Self.status(503, retryAfter: "7")) == 7_000)
    }

    @Test func aShortRetryAfterDoesntShortenTheBackoff() {
        #expect(wait(after: Self.status(429, retryAfter: "0"), attempts: 3) == 2_000)
    }

    @Test func aRetryAfterDateIsMeasuredOnTheServersClock() {
        let serverNow = ["Date": "Wed, 21 Oct 2015 07:28:00 GMT"]
        let failure = Self.status(503, retryAfter: "Wed, 21 Oct 2015 07:28:30 GMT", headers: serverNow)
        #expect(wait(after: failure) == 30_000)
    }

    @Test func aRetryAfterDateWithoutADateHeaderIsMeasuredOnTheDevicesClock() throws {
        let deviceNow = try Date.HTTPFormatStyle().parse("Wed, 21 Oct 2015 07:28:00 GMT")
        let failure = Self.status(503, retryAfter: "Wed, 21 Oct 2015 07:28:20 GMT")
        let delay = exact.delay(afterAttempt: 1, failure: failure, isIdempotent: true, randomUnit: 0, now: deviceNow)
        #expect(delay.map(milliseconds) == 20_000)
    }

    @Test func aRetryAfterDateInThePastAddsNoWait() {
        let serverNow = ["Date": "Wed, 21 Oct 2015 07:28:00 GMT"]
        let failure = Self.status(503, retryAfter: "Wed, 21 Oct 2015 07:00:00 GMT", headers: serverNow)
        #expect(wait(after: failure) == 500)
    }

    @Test func aRetryAfterLongerThanTheLongestAllowedEndsTheRetries() {
        let policy = RetryPolicy(jitter: 0, maximumRetryAfter: .seconds(60))
        #expect(wait(policy, after: Self.status(429, retryAfter: "3600")) == nil)
        #expect(wait(policy, after: Self.status(429, retryAfter: "60")) == 60_000)
    }

    @Test func aRetryAfterTooLongToCountEndsTheRetries() {
        #expect(wait(after: Self.status(503, retryAfter: String(repeating: "9", count: 400))) == nil)
    }

    @Test(arguments: ["soon", "-3", "1.5", "0x10", "", "  "])
    func aRetryAfterThatCantBeReadIsIgnored(value: String) {
        #expect(wait(after: Self.status(503, retryAfter: value)) == 500)
    }

    @Test func aRetryAfterOnAStatusNotWorthRetryingChangesNothing() {
        #expect(wait(after: Self.status(400, retryAfter: "1")) == nil)
    }
}
