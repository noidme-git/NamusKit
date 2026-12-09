import NamusKitCore
import NamusKitUI

extension ConversationModel {
    /// Shows that `author` is composing `kind` in the conversation, or that they stopped, for nil: as the app's
    /// transport hears it.
    ///
    /// Someone shows in ``composingAuthors`` until they stop, a message from them arrives, or the app hasn't heard they're
    /// composing for the model's composing timeout, so a lost "stopped" never leaves them typing. Pass them again as
    /// often as the transport hears it, each time putting their timeout off.
    ///
    /// - Parameters:
    ///   - kind: What they're composing, or nil once they stopped.
    ///   - author: Who, as the ``PeopleDirectory`` shows them.
    public func updateComposing(_ kind: Presence.Composing?, by author: AuthorSummary) {
        guard let kind else {
            endComposing(by: author.id, because: "they stopped")
            return
        }
        composingDeadlines[author.id] = stopwatch.elapsed + composingTimeout
        let composer = ComposingAuthor(author: author, kind: kind)
        if let index = composingAuthors.firstIndex(where: { $0.id == author.id }) {
            if composingAuthors[index] != composer {
                composingAuthors[index] = composer
                log.debug("\(redacted: author.id) is composing \(public: kind.logName) now")
            }
        } else {
            composingAuthors.append(composer)
            log.debug("\(redacted: author.id) started composing \(public: kind.logName)")
        }
        scheduleComposingExpiry()
    }

    /// Stops showing the person with `id` as composing.
    func endComposing(by id: String, because reason: String) {
        let wasComposing = composingDeadlines.removeValue(forKey: id) != nil
        guard wasComposing || composingAuthors.contains(where: { $0.id == id }) else { return }
        composingAuthors.removeAll { $0.id == id }
        log.debug("\(redacted: id) stopped composing: \(public: reason)")
        scheduleComposingExpiry()
    }

    /// Waits on the stopwatch for the next person composing to go quiet.
    private func scheduleComposingExpiry() {
        guard let next = composingDeadlines.values.min() else {
            tasks.cancel(.composingExpiry)
            return
        }
        let stopwatch = stopwatch
        tasks.run(.composingExpiry, Task { [weak self] in
            do {
                try await stopwatch.sleep(until: next)
            } catch {
                return
            }
            self?.expireComposing()
        })
    }

    /// Stops showing those the app hasn't heard composing for the timeout.
    private func expireComposing() {
        let reading = stopwatch.elapsed
        let quiet = Set(composingDeadlines.filter { $0.value <= reading }.keys)
        for id in quiet {
            composingDeadlines[id] = nil
        }
        if !quiet.isEmpty {
            composingAuthors.removeAll { quiet.contains($0.id) }
            log.debug("\(quiet.count) stopped composing, unheard for \(composingTimeout)")
        }
        scheduleComposingExpiry()
    }
}

extension Presence.Composing {
    /// What's being composed, for logs.
    var logName: String {
        switch self {
        case .text: "text"
        case .audio: "audio"
        case .media: "media"
        }
    }
}
