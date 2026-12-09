import NamusKitCore

extension Log {
    /// Runs `body`, and logs what it throws as "Couldn't <action> <subject>: <error>", with the subject redacted: a
    /// warning for a request or received data this kit turned down, and an error for anything else.
    ///
    /// - Parameters:
    ///   - action: What was being done, such as "save conversation": fixed text, which is safe to log.
    ///   - subject: The identifier it was done to, if any, which is redacted.
    ///   - body: The work.
    func recordingFailure<Result>(
        to action: StaticString,
        _ subject: (any CustomStringConvertible)? = nil,
        _ body: () throws -> Result
    ) rethrows -> Result {
        do {
            return try body()
        } catch {
            write(failure: error, to: action, subject)
            throw error
        }
    }

    /// Runs `body` on the caller's actor, and logs what it throws, as ``recordingFailure(to:_:_:)`` does for work
    /// that waits.
    func recordingFailure<Result>(
        to action: StaticString,
        _ subject: (any CustomStringConvertible)? = nil,
        isolation: isolated (any Actor)? = #isolation,
        _ body: () async throws -> Result
    ) async rethrows -> Result {
        do {
            return try await body()
        } catch {
            write(failure: error, to: action, subject)
            throw error
        }
    }

    private func write(failure error: any Error, to action: StaticString, _ subject: (any CustomStringConvertible)?) {
        let level = MessagingError.logLevel(of: error)
        if let subject {
            write("Couldn't \(public: action) \(redacted: subject): \(error)", at: level)
        } else {
            write("Couldn't \(public: action): \(error)", at: level)
        }
    }
}
