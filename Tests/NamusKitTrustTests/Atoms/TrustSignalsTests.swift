import Foundation
import NamusKitTrust
import Testing

/// Two sources' signals about one person merge into what both know: the earliest first sighting, every mark once, the
/// shortest distance and the larger count of shared contacts.
struct TrustSignalsTests {
    @Test("Merging keeps the earlier date, the shorter distance and the larger count, whichever side has them")
    func mergingKeepsTheClosest() {
        let contacts = TrustSignals(firstSeenDate: Samples.day(-3), distance: 2, sharedContacts: 4)
        let server = TrustSignals(firstSeenDate: Samples.day(-40), distance: 1, sharedContacts: 1)
        let expected = TrustSignals(firstSeenDate: Samples.day(-40), distance: 1, sharedContacts: 4)
        #expect(contacts.merging(server) == expected)
        #expect(server.merging(contacts) == expected)
    }

    @Test("What only one side knows stands as that side tells it")
    func mergingKeepsWhatOneSideKnows() {
        let known = TrustSignals(
            firstSeenDate: Samples.day(-3),
            marks: [Samples.phoneMark()],
            distance: 2,
            sharedContacts: 4
        )
        #expect(known.merging(TrustSignals()) == known)
        #expect(TrustSignals().merging(known) == known)
    }

    @Test("Merging keeps every mark once, in the order the two sides told them")
    func mergingKeepsEveryMarkOnce() {
        let first = Samples.phoneMark("mark-1")
        let second = Samples.phoneMark("mark-2", by: Samples.otherIssuer)
        let third = Samples.phoneMark("mark-3", expirationDate: Samples.day(1))
        let one = TrustSignals(marks: [first, second, first])
        let other = TrustSignals(marks: [third, second])
        #expect(one.merging(other).marks == [first, second, third])
    }

    @Test("Two copies of one mark that differ are both kept, for the policy to weigh")
    func mergingKeepsDifferingCopies() {
        let older = Samples.phoneMark(expirationDate: Samples.day(-1))
        let renewed = Samples.phoneMark(expirationDate: Samples.day(365))
        #expect(TrustSignals(marks: [older]).merging(TrustSignals(marks: [renewed])).marks == [older, renewed])
    }
}
