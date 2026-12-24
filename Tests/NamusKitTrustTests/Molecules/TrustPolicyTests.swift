import Foundation
import NamusKitCore
import NamusKitTrust
import Testing

/// A policy weighs a person's signals: who stands where, which marks count, and when an account is new.
struct TrustPolicyTests {
    /// The policy the tests weigh with: one operator, one more trusted issuer, and the defaults.
    static let policy = TrustPolicy(operators: [Samples.support], trustedIssuers: [Samples.support, Samples.issuer])

    /// `person`'s assessment by `policy` at ``Samples/now``, for ``Samples/myself``.
    static func assess(
        _ person: PersonID,
        _ signals: TrustSignals = TrustSignals(),
        by policy: TrustPolicy = TrustPolicyTests.policy
    ) -> TrustAssessment {
        policy.assess(person, me: Samples.myself, signals: signals, at: Samples.now)
    }

    // MARK: Standing

    @Test("The person using the app stands as themself, whatever their signals say")
    func meStandsAsMe() {
        #expect(Self.assess(Samples.myself, TrustSignals(distance: 5)).standing == .me)
    }

    @Test("An operator's own key stands as an operator, even unseen and far away")
    func operatorStandsAsOperator() {
        #expect(Self.assess(Samples.support).standing == .operator)
    }

    @Test("Someone within the known distance stands as known, and one step further doesn't")
    func knownWithinTheDistance() {
        #expect(Self.assess(Samples.friend, TrustSignals(distance: 1)).standing == .known)
        #expect(Self.assess(Samples.friendOfFriend, TrustSignals(distance: 2)).standing == .known)
        #expect(Self.assess(Samples.stranger, TrustSignals(distance: 3)).standing == .unknown)
    }

    @Test("A stranger with a valid mark from a trusted issuer stands as checked")
    func checkedWithATrustedMark() {
        let mark = Samples.phoneMark(expirationDate: Samples.day(30))
        let assessment = Self.assess(Samples.stranger, TrustSignals(marks: [mark]))
        #expect(assessment.standing == .checked)
        #expect(assessment.marks == [mark])
    }

    @Test("Someone known keeps standing as known when a mark counts too")
    func knownOutranksChecked() {
        let signals = TrustSignals(marks: [Samples.phoneMark(about: Samples.friend)], distance: 1)
        let assessment = Self.assess(Samples.friend, signals)
        #expect(assessment.standing == .known)
        #expect(assessment.marks.count == 1)
    }

    @Test("A stranger with no mark that counts, and no distance, stands as unknown")
    func unknownWithNothing() {
        #expect(Self.assess(Samples.stranger).standing == .unknown)
    }

    @Test("Only the operators' own keys stand as an operator: a mark an operator issued doesn't make one")
    func operatorStandingOnlyByKey() {
        let mark = Samples.phoneMark(by: Samples.support)
        #expect(Self.assess(Samples.stranger, TrustSignals(marks: [mark])).standing == .checked)
    }

    // MARK: Marks that count

    @Test("A mark from an untrusted issuer is ignored")
    func untrustedIssuerIgnored() {
        let signals = TrustSignals(marks: [Samples.phoneMark(by: Samples.otherIssuer)])
        let assessment = Self.assess(Samples.stranger, signals)
        #expect(assessment.standing == .unknown)
        #expect(assessment.marks.isEmpty)
    }

    @Test("A mark that no longer holds is ignored, from the moment it expires")
    func expiredMarkIgnored() {
        let expiring = Samples.phoneMark(expirationDate: Samples.now)
        #expect(Self.assess(Samples.stranger, TrustSignals(marks: [expiring])).marks.isEmpty)
    }

    @Test("A mark about someone else is ignored, whoever presents it")
    func someoneElsesMarkIgnored() {
        let theirs = Samples.phoneMark(about: Samples.friend)
        let assessment = Self.assess(Samples.stranger, TrustSignals(marks: [theirs]))
        #expect(assessment.standing == .unknown)
        #expect(assessment.marks.isEmpty)
    }

    @Test("With no trusted issuers named, the operators' marks count and no one else's")
    func operatorsIssueWhenNoneNamed() {
        let policy = TrustPolicy(operators: [Samples.support])
        let byOperator = Samples.phoneMark("mark-1", by: Samples.support)
        let byIssuer = Samples.phoneMark("mark-2", by: Samples.issuer)
        let signals = TrustSignals(marks: [byOperator, byIssuer])
        #expect(Self.assess(Samples.stranger, signals, by: policy).marks == [byOperator])
    }

    @Test("Trusted issuers named without the operators leave the operators' marks out")
    func namedIssuersOnly() {
        let policy = TrustPolicy(operators: [Samples.support], trustedIssuers: [Samples.issuer])
        let byOperator = Samples.phoneMark("mark-1", by: Samples.support)
        let byIssuer = Samples.phoneMark("mark-2", by: Samples.issuer)
        let signals = TrustSignals(marks: [byOperator, byIssuer])
        #expect(Self.assess(Samples.stranger, signals, by: policy).marks == [byIssuer])
    }

    @Test("Two held copies of one issuer's mark count once: the one that holds longest, in the first's place")
    func oneCopyOfEachMarkCounts() {
        let sooner = Samples.phoneMark(expirationDate: Samples.day(10))
        let later = Samples.phoneMark(expirationDate: Samples.day(365))
        let endless = Samples.phoneMark()
        let other = Samples.phoneMark("mark-2")
        #expect(Self.assess(Samples.stranger, TrustSignals(marks: [sooner, later])).marks == [later])
        #expect(Self.assess(Samples.stranger, TrustSignals(marks: [later, sooner])).marks == [later])
        #expect(Self.assess(Samples.stranger, TrustSignals(marks: [sooner, other, endless, later])).marks == [
            endless, other
        ])
    }

    @Test("Two issuers' marks that share an identifier are two marks")
    func oneIdentifierFromTwoIssuers() {
        let byOperator = Samples.phoneMark("mark-1", by: Samples.support)
        let byIssuer = Samples.phoneMark("mark-1", by: Samples.issuer)
        #expect(Self.assess(Samples.stranger, TrustSignals(marks: [byOperator, byIssuer])).marks == [
            byOperator, byIssuer
        ])
    }

    @Test("The marks that count are kept for the person themself and an operator too")
    func marksKeptAtEveryStanding() {
        let mine = Samples.phoneMark(about: Samples.myself)
        let theirs = Samples.phoneMark(about: Samples.support)
        #expect(Self.assess(Samples.myself, TrustSignals(marks: [mine])).marks == [mine])
        #expect(Self.assess(Samples.support, TrustSignals(marks: [theirs])).marks == [theirs])
    }

    // MARK: New accounts

    @Test("An account first seen less than 14 days ago is new, and one seen 14 days ago isn't")
    func newAccountAtFourteenDays() {
        let justNew = TrustSignals(firstSeenDate: Samples.day(-14).addingTimeInterval(1))
        let justOld = TrustSignals(firstSeenDate: Samples.day(-14))
        #expect(Self.assess(Samples.stranger, justNew).isNewAccount)
        #expect(Self.assess(Samples.stranger, justOld).isNewAccount == false)
    }

    @Test("An account no source has a first-seen date for is new")
    func newAccountWithNoDate() {
        #expect(Self.assess(Samples.stranger).isNewAccount)
    }

    @Test("An account first seen after the moment assessed, by a clock ahead of the device's, is new")
    func newAccountSeenInTheFuture() {
        #expect(Self.assess(Samples.stranger, TrustSignals(firstSeenDate: Samples.day(1))).isNewAccount)
    }

    @Test("The age for a new account is the policy's")
    func newAccountAgeIsThePolicys() {
        let policy = TrustPolicy(operators: [Samples.support], newAccountAge: .seconds(3 * 86_400))
        let signals = TrustSignals(firstSeenDate: Samples.day(-4))
        #expect(Self.assess(Samples.stranger, signals, by: policy).isNewAccount == false)
        #expect(Self.assess(Samples.stranger, signals).isNewAccount)
    }

    @Test("A new account is told whatever the standing, for a screen to decide")
    func newAccountAtEveryStanding() {
        #expect(Self.assess(Samples.support).isNewAccount)
        #expect(Self.assess(Samples.friend, TrustSignals(distance: 1)).isNewAccount)
    }

    @Test("The known distance is the policy's")
    func knownDistanceIsThePolicys() {
        let policy = TrustPolicy(operators: [Samples.support], knownDistance: 1)
        let signals = TrustSignals(distance: 2)
        #expect(Self.assess(Samples.friendOfFriend, signals, by: policy).standing == .unknown)
    }
}
