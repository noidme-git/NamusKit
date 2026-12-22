import NamusKitCore
import NamusKitIdentity
import NamusKitUI

extension ConversationModel {
    /// Shows that the person with fingerprint `person` is composing `kind` in the conversation, or that they
    /// stopped, for nil: as the app's transport hears it.
    ///
    /// Someone shows in ``composingAuthors``, as the ``PeopleDirectory`` shows them, until they stop, a message from
    /// them arrives, or the app hasn't heard they're composing for the model's composing timeout, so a lost "stopped"
    /// never leaves them typing. Pass them again as often as the transport hears it, each time putting their timeout
    /// off.
    ///
    /// - Parameters:
    ///   - kind: What they're composing, or nil once they stopped.
    ///   - person: Who: their fingerprint, as their messages' author.
    public func updateComposing(_ kind: Presence.Composing?, by person: Fingerprint) {
        guard let kind else {
            endComposing(by: person, because: "they stopped")
            return
        }
        composingDeadlines[person] = stopwatch.elapsed + composingTimeout
        let composer = ComposingAuthor(author: people.summary(of: person), kind: kind)
        if let index = composingAuthors.firstIndex(where: { $0.id == person }) {
            if composingAuthors[index] != composer {
                composingAuthors[index] = composer
                log.debug("\(redacted: person) is composing \(public: kind.logName) now")
            }
        } else {
            composingAuthors.append(composer)
            log.debug("\(redacted: person) started composing \(public: kind.logName)")
        }
        scheduleComposingExpiry()
    }

    /// Shows those composing as ``people`` shows them now, in the order they started, each composing what they were.
    func showComposingAuthorsAsPeopleDo() {
        let shown = composingAuthors.map { ComposingAuthor(author: people.summary(of: $0.id), kind: $0.kind) }
        guard shown != composingAuthors else { return }
        composingAuthors = shown
    }

    /// Stops showing the person with fingerprint `person` as composing.
    func endComposing(by person: Fingerprint, because reason: String) {
        let wasComposing = composingDeadlines.removeValue(forKey: person) != nil
        guard wasComposing || composingAuthors.contains(where: { $0.id == person }) else { return }
        composingAuthors.removeAll { $0.id == person }
        log.debug("\(redacted: person) stopped composing: \(public: reason)")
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
