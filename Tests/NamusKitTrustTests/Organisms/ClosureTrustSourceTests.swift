import NamusKitCore
import NamusKitTrust
import Testing

/// A closure source answers with what its closure knows of the people it's asked about, and fails as it fails.
@Suite(.timeLimit(.minutes(1)))
struct ClosureTrustSourceTests {
    /// The people the closure was asked about, call by call.
    actor Questions {
        private(set) var asked: [Set<PersonID>] = []

        func record(_ people: Set<PersonID>) {
            asked.append(people)
        }
    }

    @Test("A closure source answers with its closure's signals, asked about the same people")
    func answers() async throws {
        let questions = Questions()
        let contacts: [PersonID: TrustSignals] = [Samples.friend: TrustSignals(distance: 1, sharedContacts: 3)]
        let source = ClosureTrustSource { people in
            await questions.record(people)
            return contacts.filter { people.contains($0.key) }
        }
        let answer = try await source.signals(for: [Samples.friend, Samples.stranger])
        #expect(answer == contacts)
        #expect(await questions.asked == [[Samples.friend, Samples.stranger]])
    }

    @Test("A closure source throws what its closure throws")
    func throwsItsClosuresError() async {
        let source = ClosureTrustSource { _ in throw TrustError.unavailable }
        await #expect(throws: TrustError.unavailable) {
            try await source.signals(for: [Samples.friend])
        }
    }
}
