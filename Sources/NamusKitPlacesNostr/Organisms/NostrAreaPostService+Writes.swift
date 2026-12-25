import NamusKitCore
import NamusKitPlaces

extension NostrAreaPostService {
    // MARK: Answering once

    /// The service's writes, each answered once for its key: the publishes and the withdrawals.
    struct Writes {
        /// The answers of the publishes, and the publishes being sent now.
        var publishes = KeyedAnswers<AreaPost<Body>.Publication>()
        /// The withdrawals done, and the withdrawals being sent now.
        var withdrawals = KeyedAnswers<Void>()

        /// Forgets every answer, so each key is sent again; a write being sent now goes on to its answer.
        mutating func forgetAnswers() {
            publishes.answers = [:]
            withdrawals.answers = [:]
        }
    }

    /// The writes of one kind: the answer of each under its key, and the writes being sent now, so one sent again
    /// while the first is being sent waits for that one's answer.
    struct KeyedAnswers<Answer: Sendable> {
        var answers: [AreaPost<Body>.WriteKey: Answer] = [:]
        var running: [AreaPost<Body>.WriteKey: Task<Answer, any Error>] = [:]
    }

    /// Answers the write `key` names once among those of `kind`: with the answer kept for it; while a write with its
    /// key is being sent, with that one's answer; or else with what `write` gives, kept unless it throws, so a key
    /// whose write threw is sent again. The write runs to its answer even when the task that asked for it is
    /// cancelled, so none is left half-sent.
    func once<Answer: Sendable>(
        _ key: AreaPost<Body>.WriteKey,
        in kind: WritableKeyPath<Writes, KeyedAnswers<Answer>>,
        _ write: @escaping @Sendable () async throws -> Answer
    ) async throws(AreaPostError) -> Answer {
        if let answer = writes[keyPath: kind].answers[key] {
            log.debug("Write \(redacted: key.rawValue) is answered already")
            return answer
        }
        if let first = writes[keyPath: kind].running[key] {
            log.debug("Write \(redacted: key.rawValue) is being sent already")
            return try await Self.answer(of: first)
        }
        let task = Task { try await write() }
        writes[keyPath: kind].running[key] = task
        defer { writes[keyPath: kind].running[key] = nil }
        let answer = try await Self.answer(of: task)
        writes[keyPath: kind].answers[key] = answer
        return answer
    }

    /// What a write's task gave.
    private static func answer<Answer: Sendable>(
        of task: Task<Answer, any Error>
    ) async throws(AreaPostError) -> Answer {
        do {
            return try await task.value
        } catch let error as AreaPostError {
            throw error
        } catch {
            throw .unavailable
        }
    }
}
