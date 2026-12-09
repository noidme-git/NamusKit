import Foundation
import NamusKitChatUI
import NamusKitMessaging
import Testing

/// Messages run together by author, direction and day, and, when the policy says, by how long between them.
struct RunPolicyTests {
    let policy = RunPolicy()

    @Test("One author's messages on one day run together, however far apart")
    func sameAuthorSameDay() {
        let first = incoming("One", at: 60)
        let second = incoming("Two", at: 20 * 3_600)
        #expect(policy.continues(first, with: second, in: utc))
    }

    @Test("Another author starts a new run")
    func anotherAuthor() {
        #expect(!policy.continues(incoming("One", from: asha), with: incoming("Two", from: ravi), in: utc))
        #expect(!policy.continues(incoming("One"), with: outgoing("Two"), in: utc))
    }

    @Test("A new day starts a new run, in the calendar given")
    func newDay() {
        let late = incoming("Late", at: 23 * 3_600 + 59 * 60)
        let early = incoming("Early", at: 24 * 3_600 + 60)
        #expect(!policy.continues(late, with: early, in: utc))
        var ahead = utc
        ahead.timeZone = TimeZone(secondsFromGMT: 5 * 3_600 + 30 * 60)!
        // 23:59 and 00:01 UTC are 05:29 and 05:31 five and a half hours ahead: one day there.
        #expect(policy.continues(late, with: early, in: ahead))
    }

    @Test("A pause longer than the maximum gap starts a new run; one as long continues it")
    func maximumGap() {
        let policy = RunPolicy(maximumGap: .seconds(300))
        let first = incoming("One", at: 0)
        #expect(policy.continues(first, with: incoming("Two", at: 300), in: utc))
        #expect(!policy.continues(first, with: incoming("Two", at: 301), in: utc))
    }

    @Test("A message dated before the one above it, by a clock that ran behind, is measured by the pause between")
    func outOfOrderDates() {
        let policy = RunPolicy(maximumGap: .seconds(60))
        #expect(policy.continues(incoming("One", at: 100), with: incoming("Two", at: 70), in: utc))
        #expect(!policy.continues(incoming("One", at: 100), with: incoming("Two", at: 10), in: utc))
    }

    @Test("A deleted message stays in its author's run")
    func deletedStays() {
        #expect(policy.continues(incoming("One"), with: incoming("", isDeleted: true), in: utc))
    }
}
