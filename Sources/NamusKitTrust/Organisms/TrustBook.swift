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
/// A screen asks for a batch, such as the people on its rows, and the book asks its sources only about those it holds
/// no fresh answer for, all at once. It merges their answers with ``TrustSignals/merging(_:)``, in the order the
/// sources were given, and weighs each person at the moment of the question, so a mark that expires while its answer
/// is kept stops counting.
///
/// A source that throws, or doesn't answer within the time limit on the book's clock, drops out of that answer, and the
/// book goes on with the others. An answer some source dropped out of is given, but not kept, so the next question
/// asks the sources again. The book keeps an answer for its freshness window, an hour by default; ``invalidate(_:)``
/// forgets one person's sooner, and a data wipe forgets them all. An answer under way when either happens is given to
/// the question that asked for it, but not kept.
public actor TrustBook {
    /// A merged answer the book keeps, and when it came.
    private struct Entry {
        /// What the sources knew of the person, merged.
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
    /// The answers kept, by person.
    private var entries: [PersonID: Entry] = [:]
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
    ///   - log: Where the book writes, under "trust.book", how many people it was asked about, how many it found
    ///     kept, and the sources that dropped out, by their place in `sources`; never a person's identifier, even
    ///     redacted, or a mark's words.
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

    /// How far `person` can be trusted, from the answer kept for them, or from the sources when none is fresh.
    ///
    /// It waits at most the time limit for the sources, and answers with what those that answered know: a person
    /// no source knows is weighed with no signals at all.
    public func assessment(of person: PersonID) async -> TrustAssessment {
        let known = await signals(of: [person])
        return policy.assess(person, me: me, signals: known[person] ?? TrustSignals(), at: now())
    }

    /// How far each of `people` can be trusted, keyed by person: one question to every source about all those the book
    /// holds no fresh answer for, which is how a screen should ask about the people on its rows.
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

    /// What is known of each of `people`, merged: kept where fresh, asked of the sources otherwise.
    private func signals(of people: Set<PersonID>) async -> [PersonID: TrustSignals] {
        let asked = stopwatch.elapsed
        var known: [PersonID: TrustSignals] = [:]
        for person in people {
            if let entry = entries[person], asked - entry.reading < freshness {
                known[person] = entry.signals
            }
        }
        let missing = people.subtracting(known.keys)
        guard missing.isEmpty == false else {
            log.debug("Answered \(people.count) from the book, asking no source")
            return known
        }
        let (asking, found) = (missing.count, known.count)
        log.info("Asking \(sources.count) source(s) about \(asking) of \(people.count); \(found) found in the book")
        lastLookup += 1
        let lookup = lastLookup
        lookups[lookup] = missing
        let outcomes = await ask(about: missing)
        let keepable = lookups.removeValue(forKey: lookup) ?? []
        let answers = answers(from: outcomes)
        var merged: [PersonID: TrustSignals] = [:]
        for person in missing {
            merged[person] = answers.reduce(TrustSignals()) { $0.merging($1[person] ?? TrustSignals()) }
        }
        if answers.count == sources.count {
            let kept = merged.filter { keepable.contains($0.key) }
            keep(kept)
            log.debug("Kept \(kept.count) of \(missing.count) answer(s) for \(freshness)")
        } else {
            let left = sources.count - answers.count
            log.debug("Kept none of the \(missing.count) answer(s): \(left) of \(sources.count) source(s) left out")
        }
        return known.merging(merged) { $1 }
    }

    /// Forgets what the book keeps of `person`, so the next question about them asks the sources again, as when the
    /// app learns something new of them.
    public func invalidate(_ person: PersonID) {
        entries[person] = nil
        for lookup in lookups.keys {
            lookups[lookup]?.remove(person)
        }
        log.debug("Forgot one person's answer")
    }

    /// Adds the book's step to a data wipe, named "trust-book": it forgets every answer kept, and every answer under
    /// way. The book keeps its answers in memory only, so nothing is left once it has run.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("trust-book") { await self.removeAll() })
    }

    /// Forgets every answer kept, and every answer under way.
    private func removeAll() {
        let count = entries.count
        entries.removeAll()
        for lookup in lookups.keys {
            lookups[lookup] = []
        }
        log.info("Wiped the book: \(count) kept answer(s) removed")
    }

    /// Keeps `answers`, from now until they're as old as the freshness window.
    private func keep(_ answers: [PersonID: TrustSignals]) {
        let reading = stopwatch.elapsed
        // Answers past the window go as new ones come, so the book holds only those it could still give.
        entries = entries.filter { reading - $0.value.reading < freshness }
        for (person, signals) in answers {
            entries[person] = Entry(signals: signals, reading: reading)
        }
    }

    /// The answers of the sources that answered, in the sources' order, having logged why each of the others dropped
    /// out, by its place among the sources.
    private func answers(from outcomes: [Outcome]) -> [[PersonID: TrustSignals]] {
        var answers: [[PersonID: TrustSignals]] = []
        for (place, outcome) in outcomes.enumerated() {
            switch outcome {
            case .answered(let answer):
                answers.append(answer)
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

    /// How each source, in the sources' order, answered the question about `people`, all asked at once.
    private func ask(about people: Set<PersonID>) async -> [Outcome] {
        await withTaskGroup(of: (Int, Outcome).self) { group in
            for (index, source) in sources.enumerated() {
                group.addTask { [stopwatch, sourceTimeLimit] in
                    (index, await Self.ask(source, about: people, within: sourceTimeLimit, on: stopwatch))
                }
            }
            var outcomes = [Outcome](repeating: .cancelled, count: sources.count)
            for await (index, outcome) in group {
                outcomes[index] = outcome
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
