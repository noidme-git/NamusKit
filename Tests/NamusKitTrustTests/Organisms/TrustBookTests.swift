import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitTrust
import Testing

/// A trust book asks its sources about the people it's asked about, merges and weighs their answers, and keeps each
/// source's for its freshness window; a source that fails or doesn't answer in time drops out and is asked again, and a
/// wipe empties the book.
@Suite(.timeLimit(.minutes(1)))
struct TrustBookTests {
    /// The clock the books measure on, and whose date they weigh at, starting at ``Samples/now``.
    let clock = ManualClock(startDate: Samples.now)

    /// The policy the books weigh with: one operator, one more trusted issuer, and the defaults.
    static let policy = TrustPolicy(operators: [Samples.support], trustedIssuers: [Samples.support, Samples.issuer])

    /// A book for ``Samples/myself`` over `sources`, on the test's clock, with the defaults otherwise.
    func makeBook(_ sources: [any TrustSource]) -> TrustBook {
        TrustBook(
            me: Samples.myself,
            sources: sources,
            policy: Self.policy,
            clock: clock,
            now: { [clock] in clock.date }
        )
    }

    // MARK: Keeping answers

    @Test("An answer is kept for an hour, and the sources are asked again once it's that old")
    func keepsAnswersForTheFreshnessWindow() async {
        let contacts = ScriptedSource(knowing: [Samples.friend: TrustSignals(distance: 1)])
        let book = makeBook([contacts])

        #expect(await book.assessment(of: Samples.friend).standing == .known)
        clock.advance(by: .seconds(3_599))
        #expect(await book.assessment(of: Samples.friend).standing == .known)
        #expect(await contacts.asked == [[Samples.friend]])

        clock.advance(by: .seconds(1))
        #expect(await book.assessment(of: Samples.friend).standing == .known)
        #expect(await contacts.asked == [[Samples.friend], [Samples.friend]])
    }

    @Test("A kept answer is weighed again at each question, so a mark that expires while it's kept stops counting")
    func weighsAKeptAnswerAtThePresentDate() async {
        let mark = Samples.phoneMark(expirationDate: Samples.now.addingTimeInterval(600))
        let server = ScriptedSource(knowing: [Samples.stranger: TrustSignals(marks: [mark])])
        let book = makeBook([server])

        #expect(await book.assessment(of: Samples.stranger) == TrustAssessment(
            standing: .checked,
            marks: [mark],
            isNewAccount: true
        ))
        clock.advance(by: .seconds(600))
        #expect(await book.assessment(of: Samples.stranger) == TrustAssessment(standing: .unknown, isNewAccount: true))
        #expect(await server.asked.count == 1)
    }

    @Test("A batch asks the sources only about the people it holds no fresh answer for")
    func asksOnlyAboutThePeopleItDoesntKnow() async {
        let contacts = ScriptedSource(knowing: [Samples.friend: TrustSignals(distance: 1)])
        let book = makeBook([contacts])

        _ = await book.assessment(of: Samples.friend)
        let answers = await book.assessments(of: [Samples.friend, Samples.stranger])
        _ = await book.assessments(of: [Samples.friend, Samples.stranger])

        #expect(answers.mapValues(\.standing) == [Samples.friend: .known, Samples.stranger: .unknown])
        #expect(await contacts.asked == [[Samples.friend], [Samples.stranger]])
    }

    // MARK: Asking the sources

    @Test("Every source is asked at once about the same people, and their answers are merged in the sources' order")
    func mergesEverySourcesAnswer() async {
        let first = Samples.phoneMark("mark-1")
        let second = Samples.phoneMark("mark-2")
        let contacts = ScriptedSource(knowing: [
            Samples.friend: TrustSignals(distance: 1, sharedContacts: 4),
            Samples.stranger: TrustSignals(marks: [first])
        ])
        let server = ScriptedSource(knowing: [
            Samples.friend: TrustSignals(firstSeenDate: Samples.day(-400), sharedContacts: 2),
            Samples.stranger: TrustSignals(firstSeenDate: Samples.day(-3), marks: [second, first])
        ])
        let book = makeBook([contacts, server])
        await contacts.holdNextAnswer()

        // A child task, so the suite's time limit cancels it with the test.
        async let answers = book.assessments(of: [Samples.friend, Samples.stranger])
        // The server is asked, and answers, while the contacts still hold their answer back.
        #expect(await eventually { await server.asked.count == 1 })
        await contacts.release()

        #expect(await answers == [
            Samples.friend: TrustAssessment(standing: .known, isNewAccount: false),
            Samples.stranger: TrustAssessment(standing: .checked, marks: [first, second], isNewAccount: true)
        ])
        #expect(await contacts.asked == [[Samples.friend, Samples.stranger]])
        #expect(await server.asked == [[Samples.friend, Samples.stranger]])
    }

    @Test("A source that keeps failing is asked again at each question, and only it: the others' answers stay kept")
    func asksOnlyASourceThatFailsAgain() async {
        let server = ScriptedSource(.fail(.unavailable))
        let contacts = ScriptedSource(knowing: [Samples.friend: TrustSignals(distance: 1)])
        let book = makeBook([server, contacts])

        #expect(await book.assessment(of: Samples.friend).standing == .known)
        clock.advance(by: .seconds(60))
        #expect(await book.assessment(of: Samples.friend).standing == .known)

        #expect(await server.asked == [[Samples.friend], [Samples.friend]])
        #expect(await contacts.asked == [[Samples.friend]])
    }

    @Test("In one batch each source is asked only about the people it holds no fresh answer for")
    func asksEachSourceAboutItsOwnPeople() async {
        let server = ScriptedSource(.fail(.unavailable))
        let contacts = ScriptedSource(knowing: [Samples.friend: TrustSignals(distance: 1)])
        let book = makeBook([server, contacts])

        _ = await book.assessment(of: Samples.friend)
        await server.set(.answer)
        _ = await book.assessments(of: [Samples.friend, Samples.stranger])

        // The server failed the first time, so it holds nothing on the friend; the contacts' answer is still fresh.
        #expect(await server.asked == [[Samples.friend], [Samples.friend, Samples.stranger]])
        #expect(await contacts.asked == [[Samples.friend], [Samples.stranger]])
    }

    @Test("Each source's answer is kept for an hour from when that source gave it")
    func keepsEachSourcesAnswerForItsOwnHour() async {
        let server = ScriptedSource(.fail(.unavailable))
        let contacts = ScriptedSource(knowing: [Samples.friend: TrustSignals(distance: 1)])
        let book = makeBook([server, contacts])

        /// How many questions each source was asked, the server's first.
        func asked() async -> [Int] {
            [await server.asked.count, await contacts.asked.count]
        }

        _ = await book.assessment(of: Samples.friend)
        #expect(await asked() == [1, 1])
        clock.advance(by: .seconds(1_800))
        await server.set(.answer)
        _ = await book.assessment(of: Samples.friend)
        #expect(await asked() == [2, 1])
        // The contacts' answer, from the first question, is an hour old; the server's, from the second, half an hour.
        clock.advance(by: .seconds(1_800))
        _ = await book.assessment(of: Samples.friend)
        #expect(await asked() == [2, 2])
        // And now the server's is an hour old, and the contacts' half an hour.
        clock.advance(by: .seconds(1_800))
        _ = await book.assessment(of: Samples.friend)
        #expect(await asked() == [3, 2])
    }

    @Test("Kept answers and new ones are merged in the sources' order, whichever came first")
    func mergesKeptAndNewAnswersInTheSourcesOrder() async {
        let first = Samples.phoneMark("mark-1")
        let second = Samples.phoneMark("mark-2")
        let contacts = ScriptedSource(knowing: [Samples.stranger: TrustSignals(marks: [first])])
        let server = ScriptedSource(knowing: [Samples.stranger: TrustSignals(marks: [second, first])], .fail(.refused))
        let book = makeBook([contacts, server])

        #expect(await book.assessment(of: Samples.stranger).marks == [first])
        await server.set(.answer)
        #expect(await book.assessment(of: Samples.stranger).marks == [first, second])
        #expect(await contacts.asked.count == 1)
    }

    @Test("A source that doesn't answer within five seconds drops out of that answer, and is asked again next time")
    func dropsASourceThatHangs() async {
        let server = ScriptedSource(.hang)
        let contacts = ScriptedSource(knowing: [Samples.friend: TrustSignals(distance: 1)])
        let book = makeBook([server, contacts])

        async let answer = book.assessment(of: Samples.friend)
        #expect(await eventually {
            let asked = (await server.asked.count, await contacts.asked.count)
            return asked == (1, 1)
        })
        // Only the hanging source's time limit is left running, and it ends five seconds after it was asked.
        #expect(await eventually { clock.pendingWaits == [.seconds(5)] })
        clock.advance(by: .seconds(4))
        #expect(clock.pendingWaits == [.seconds(1)])
        clock.advance(by: .seconds(1))
        #expect(await answer.standing == .known)

        await server.set(.answer)
        _ = await book.assessment(of: Samples.friend)
        #expect(await server.asked.count == 2)
        #expect(await contacts.asked.count == 1)
    }

    // MARK: Forgetting

    @Test("An invalidated person is asked about again at the next question, and only they are")
    func asksAgainAboutAnInvalidatedPerson() async {
        let contacts = ScriptedSource(knowing: [Samples.friend: TrustSignals(distance: 1)])
        let book = makeBook([contacts])

        _ = await book.assessments(of: [Samples.friend, Samples.stranger])
        await book.invalidate(Samples.friend)
        _ = await book.assessments(of: [Samples.friend, Samples.stranger])

        #expect(await contacts.asked == [[Samples.friend, Samples.stranger], [Samples.friend]])
    }

    @Test("An answer under way when its person is invalidated is given, but not kept")
    func doesntKeepAnAnswerInvalidatedWhileUnderWay() async {
        let contacts = ScriptedSource(knowing: [Samples.friend: TrustSignals(distance: 1)])
        let book = makeBook([contacts])
        await contacts.holdNextAnswer()

        async let answers = book.assessments(of: [Samples.friend, Samples.stranger])
        #expect(await eventually { await contacts.asked.count == 1 })
        await book.invalidate(Samples.friend)
        await contacts.release()
        #expect(await answers[Samples.friend]?.standing == .known)

        _ = await book.assessments(of: [Samples.friend, Samples.stranger])
        #expect(await contacts.asked == [[Samples.friend, Samples.stranger], [Samples.friend]])
    }

    @Test("A data wipe empties the book, of the answers it kept and of an answer under way as it runs")
    func aDataWipeEmptiesTheBook() async {
        let contacts = ScriptedSource(knowing: [Samples.friend: TrustSignals(distance: 1)])
        let book = makeBook([contacts])
        var registry = Registry()
        book.register(into: &registry)
        let wipe = DataWipe(
            steps: registry.entries(of: DataWipe.Step.self),
            journal: InMemoryKeyValueStore(),
            clock: clock
        )

        _ = await book.assessment(of: Samples.friend)
        await contacts.holdNextAnswer()
        async let underWay = book.assessment(of: Samples.stranger)
        #expect(await eventually { await contacts.asked.count == 2 })
        let report = await wipe.run()
        await contacts.release()
        _ = await underWay

        #expect(report.succeeded == ["trust-book"])
        _ = await book.assessments(of: [Samples.friend, Samples.stranger])
        #expect(await contacts.asked == [[Samples.friend], [Samples.stranger], [Samples.friend, Samples.stranger]])
    }
}
