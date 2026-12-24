import Foundation
import NamusKitCore

/// Where an app asks how far to trust the people it shows: the book asks every source about them at once, merges what
/// they know, weighs it with the app's ``TrustPolicy``, and keeps the answers for a while.
///
/// ```swift
/// let contacts = ClosureTrustSource { people in await contactBook.trustSignals(for: people) }
/// let book = TrustBook(me: myID, sources: [contacts], policy: TrustPolicy(operators: pinnedOperatorKeys), log: log)
/// var registry = Registry()
/// book.register(into: &registry)
///
/// let shown = await book.assessments(of: Set(rows.map(\.person)))
/// ```
///
/// A screen asks for a batch, such as the people on its rows, and the book asks each source, all at once, only about
/// those it holds no fresh answer from that source for. It keeps each source's answer about each person apart, for the
/// freshness window from when that source gave it, and merges what each source knows with
/// ``TrustSignals/merging(_:)``, in the order the sources were given, whether the answer was kept or has just come. It
/// weighs each person at the moment of the question, so a mark that expires while its answer is kept stops counting.
///
/// A source that throws, or doesn't answer within the time limit on the book's clock, drops out of that answer, and the
/// book goes on with the others and keeps their answers. The one that dropped out has no answer kept, so the next
/// question asks it again, and only it: a source that keeps failing, such as contacts the person hasn't allowed yet,
/// costs one question to that source alone. A person a source was asked about and didn't name is one it knows nothing
/// of, and that answer is kept too. The book keeps an answer for its freshness window, an hour by default;
/// ``invalidate(_:)`` forgets every source's answer about one person sooner, and a data wipe forgets them all. An
/// answer under way when either happens is given to the question that asked for it, but not kept.
public actor TrustBook {
    /// One source's answer about one person that the book keeps, and when it came.
    private struct Entry {
        /// What the source knew of the person.
        let signals: TrustSignals
        /// The stopwatch's reading when the answer came.
        let reading: Duration
    }

    /// How one source's answer to a question ended.
    private enum Outcome: Sendable {
        /// It answered with what it knows, by person.
        case answered([PersonID: TrustSignals])
        /// It threw this error.
        case failed(any Error)
        /// It didn't answer within the book's time limit.
        case timedOut
        /// The question was cancelled before it answered.
        case cancelled
    }

    private let me: PersonID
    private let sources: [any TrustSource]
    private let policy: TrustPolicy
    private let freshness: Duration
    private let sourceTimeLimit: Duration
    private let stopwatch: Stopwatch
    private let now: @Sendable () -> Date
    private let log: Log
    /// The answers kept, by person, then by the place in `sources` of the source that gave each.
    private var entries: [PersonID: [Int: Entry]] = [:]
    /// The lookups under way, by number, each with the people whose answers it may still keep: an invalidation takes
    /// its person out, and a wipe takes everyone, so an answer that comes after them isn't kept.
    private var lookups: [Int: Set<PersonID>] = [:]
    /// The number of the last lookup started.
    private var lastLookup = 0

    /// Creates a book for `me` that asks `sources` and weighs their answers with `policy`.
    ///
    /// - Parameters:
    ///   - me: The person using the app.
    ///   - sources: What the app knows of people, such as its contacts. The book asks them all at once, and merges
    ///     their answers in this order.
    ///   - policy: How the book weighs what the sources know.
    ///   - freshness: How long the book keeps an answer: an hour by default.
    ///   - sourceTimeLimit: How long the book waits for each source before it leaves the source out of an answer:
    ///     5 seconds by default.
    ///   - clock: The clock the freshness window and the time limit are measured on. Tests pass one they move by hand.
    ///   - now: The date people are weighed at, which marks must be valid at.
    ///   - log: Where the book writes, under "trust.book", how many sources it asked about how many people, how many
    ///     people it found kept, how many answers it kept, and the sources that dropped out, by their place in
    ///     `sources`; never a person's identifier, even redacted, or a mark's words.
    public init(
        me: PersonID,
        sources: [any TrustSource],
        policy: TrustPolicy,
        freshness: Duration = .seconds(3_600),
        sourceTimeLimit: Duration = .seconds(5),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.me = me
        self.sources = sources
        self.policy = policy
        self.freshness = freshness
        self.sourceTimeLimit = sourceTimeLimit
        self.stopwatch = Stopwatch(clock)
        self.now = now
        var log = log
        log.category = "trust.book"
        self.log = log
    }

    /// How far `person` can be trusted, from each source's answer kept for them, and from the sources whose answers
    /// aren't fresh.
    ///
    /// It waits at most the time limit for the sources it asks, and answers with what those that answered know and
    /// what the book kept: a person no source knows is weighed with no signals at all.
    public func assessment(of person: PersonID) async -> TrustAssessment {
        let known = await signals(of: [person])
        return policy.assess(person, me: me, signals: known[person] ?? TrustSignals(), at: now())
    }

    /// How far each of `people` can be trusted, keyed by person: one question to each source about all those the book
    /// holds no fresh answer from that source for, which is how a screen should ask about the people on its rows.
    ///
    /// - Returns: An assessment for each of `people`.
    public func assessments(of people: Set<PersonID>) async -> [PersonID: TrustAssessment] {
        let known = await signals(of: people)
        let date = now()
        var assessments: [PersonID: TrustAssessment] = [:]
        for person in people {
            assessments[person] = policy.assess(person, me: me, signals: known[person] ?? TrustSignals(), at: date)
        }
        return assessments
    }

    /// What is known of each of `people`, merged in the sources' order: each source's answer kept where it's fresh,
    /// and asked of that source otherwise.
    private func signals(of people: Set<PersonID>) async -> [PersonID: TrustSignals] {
        let reading = stopwatch.elapsed
        // Each source's fresh answers, by person, and the people each source is to be asked about, by its place.
        var kept: [PersonID: [Int: TrustSignals]] = [:]
        var questions: [Int: Set<PersonID>] = [:]
        for person in people {
            for place in sources.indices {
                if let entry = entries[person]?[place], reading - entry.reading < freshness {
                    kept[person, default: [:]][place] = entry.signals
                } else {
                    questions[place, default: []].insert(person)
                }
            }
        }
        guard questions.isEmpty == false else {
            log.debug("Answered \(people.count) from the book, asking no source")
            return merged(people, kept: kept, answers: [:])
        }
        let missing = questions.values.reduce(into: Set<PersonID>()) { $0.formUnion($1) }
        let (asking, total, found) = (questions.count, sources.count, people.count - missing.count)
        let (unknown, asked) = (missing.count, people.count)
        log.info("Asking \(asking) of \(total) source(s) about \(unknown) of \(asked); \(found) found in the book")
        lastLookup += 1
        let lookup = lastLookup
        lookups[lookup] = missing
        let outcomes = await ask(questions)
        let keepable = lookups.removeValue(forKey: lookup) ?? []
        let answers = answers(from: outcomes, to: questions)
        let keptCount = keep(answers, about: keepable)
        let askedCount = questions.values.reduce(0) { $0 + $1.count }
        log.debug("Kept \(keptCount) of \(askedCount) answer(s) for \(freshness)")
        return merged(people, kept: kept, answers: answers)
    }

    /// What each of `people` is known for, each source's kept answer or new one merged in the sources' order: nothing
    /// known for a person no source knows of.
    private func merged(
        _ people: Set<PersonID>,
        kept: [PersonID: [Int: TrustSignals]],
        answers: [Int: [PersonID: TrustSignals]]
    ) -> [PersonID: TrustSignals] {
        var merged: [PersonID: TrustSignals] = [:]
        for person in people {
            merged[person] = sources.indices.reduce(TrustSignals()) { signals, place in
                guard let told = answers[place]?[person] ?? kept[person]?[place] else { return signals }
                return signals.merging(told)
            }
        }
        return merged
    }

    /// Forgets every source's answer the book keeps about `person`, so the next question about them asks the sources
    /// again, as when the app learns something new of them.
    public func invalidate(_ person: PersonID) {
        entries[person] = nil
        for lookup in lookups.keys {
            lookups[lookup]?.remove(person)
        }
        log.debug("Forgot one person's answers")
    }

    /// Adds the book's step to a data wipe, named "trust-book": it forgets every answer kept, and every answer under
    /// way. The book keeps its answers in memory only, so nothing is left once it has run.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("trust-book") { await self.removeAll() })
    }

    /// Forgets every answer kept, and every answer under way.
    private func removeAll() {
        let count = entries.values.reduce(0) { $0 + $1.count }
        entries.removeAll()
        for lookup in lookups.keys {
            lookups[lookup] = []
        }
        log.info("Wiped the book: \(count) kept answer(s) removed")
    }

    /// Keeps each source's answers about the people in `keepable`, from now until they're as old as the freshness
    /// window.
    ///
    /// - Returns: How many answers it kept, one for each source and person.
    private func keep(_ answers: [Int: [PersonID: TrustSignals]], about keepable: Set<PersonID>) -> Int {
        let reading = stopwatch.elapsed
        // Answers past the window go as new ones come, so the book holds only those it could still give.
        entries = entries.compactMapValues { bySource in
            let fresh = bySource.filter { reading - $0.value.reading < freshness }
            return fresh.isEmpty ? nil : fresh
        }
        var count = 0
        for (place, answer) in answers {
            for (person, signals) in answer where keepable.contains(person) {
                entries[person, default: [:]][place] = Entry(signals: signals, reading: reading)
                count += 1
            }
        }
        return count
    }

    /// What each source that answered told of the people it was asked about in `questions`, by its place among the
    /// sources, having logged, in that order, why each of the others dropped out.
    ///
    /// A person a source was asked about and didn't name is one it knows nothing of, so its answer about them is
    /// nothing known; a person it named that it wasn't asked about is left out.
    private func answers(
        from outcomes: [Int: Outcome],
        to questions: [Int: Set<PersonID>]
    ) -> [Int: [PersonID: TrustSignals]] {
        var answers: [Int: [PersonID: TrustSignals]] = [:]
        for (place, outcome) in outcomes.sorted(by: { $0.key < $1.key }) {
            switch outcome {
            case .answered(let answer):
                let asked = questions[place] ?? []
                answers[place] = Dictionary(uniqueKeysWithValues: asked.map { ($0, answer[$0] ?? TrustSignals()) })
            case .failed(let error):
                log.warning("Left source \(place) out of this answer: it failed with \(error)")
            case .timedOut:
                log.warning("Left source \(place) out of this answer: no answer within \(sourceTimeLimit)")
            case .cancelled:
                log.debug("Left source \(place) out of this answer: the question was cancelled")
            }
        }
        return answers
    }

    /// How each source asked in `questions` answered, by its place among the sources: each asked about its own people,
    /// all at once.
    private func ask(_ questions: [Int: Set<PersonID>]) async -> [Int: Outcome] {
        await withTaskGroup(of: (Int, Outcome).self) { group in
            for (place, people) in questions {
                let source = sources[place]
                group.addTask { [stopwatch, sourceTimeLimit] in
                    (place, await Self.ask(source, about: people, within: sourceTimeLimit, on: stopwatch))
                }
            }
            var outcomes: [Int: Outcome] = [:]
            for await (place, outcome) in group {
                outcomes[place] = outcome
            }
            return outcomes
        }
    }

    /// How `source` answered the question about `people`, held to `limit` on `stopwatch`.
    private static func ask(
        _ source: any TrustSource,
        about people: Set<PersonID>,
        within limit: Duration,
        on stopwatch: Stopwatch
    ) async -> Outcome {
        let answering: @Sendable () async throws(Deadline.Ending) -> Outcome = {
            do {
                return .answered(try await source.signals(for: people))
            } catch {
                return .failed(error)
            }
        }
        do throws(Deadline.Ending) {
            return try await Deadline.run(within: limit, on: stopwatch, orThrow: { $0 }, answering)
        } catch {
            return switch error {
            case .timedOut: .timedOut
            case .cancelled: .cancelled
            }
        }
    }
}
