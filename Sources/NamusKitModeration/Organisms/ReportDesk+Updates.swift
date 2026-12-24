import Foundation
import NamusKitCore
import NamusKitSync

// What the operator answers the reports sent, and what the outbox gives up on.
extension ReportDesk {
    /// Starts applying what the operator answers the reports sent, for the desk's life.
    func followAnswers() {
        guard tasks.task(for: .answers) == nil else { return }
        let answers = answers
        tasks.run(.answers, Task { [weak self] in
            for await answer in answers {
                await self?.handle(answer)
            }
        })
    }

    /// Starts following the outbox, for the reports it gives up on by itself, unless the desk follows it already.
    func followOutbox() async {
        guard tasks.task(for: .outboxUpdates) == nil else { return }
        let updates = await outbox.updates()
        tasks.run(.outboxUpdates, Task { [weak self] in
            for await update in updates {
                await self?.handle(update)
            }
        })
    }

    /// Applies what the operator answered a report: taken, it's sent, and leaves the outbox; refused, it fails.
    private func handle(_ answer: ReportTransport.Answer) async {
        switch answer {
        case .filed(let id, let update):
            accept(id, answer: update)
            // Taken by the operator, which stores it: the report leaves the outbox, and its payload with it.
            await outbox.acknowledge(id.rawValue, from: ReportTransport.destination(for: id), as: .delivered)
        case .refused(let id, let error):
            if fail(id) {
                log.warning("The operator refused a report, \(error): it failed")
            }
        }
    }

    /// Fails the report of a ticket the outbox gave up on by itself: it expired, or the outbox refused it.
    private func handle(_ update: Outbox.Update) {
        guard case .failed(let reason) = update.state,
              update.destination.hasPrefix(ReportTransport.destinationPrefix),
              let id = Report.ID(rawValue: update.id)
        else { return }
        let why = switch reason {
        case .expired: "it expired"
        case .refused: "it was refused"
        case .evicted: "it was pushed out"
        }
        if fail(id) {
            log.warning("The outbox gave up on a report, as \(public: why): it failed")
        }
    }

    /// Moves the ticket of the report `id` to sent, as the operator's `answer` dates it.
    private func accept(_ id: Report.ID, answer: ReportTicket.Update) {
        guard var record = records[id] else {
            log.notice("The operator took a report the desk no longer holds")
            return
        }
        let sent = ReportTicket.Update(
            number: record.ticket.number,
            state: .sent,
            date: answer.date,
            dueDate: answer.number == record.ticket.number ? answer.dueDate : nil
        )
        guard let moved = record.ticket.applying(sent) else {
            log.debug("The operator took a report whose ticket is \(public: record.ticket.state.rawValue) already")
            return
        }
        record.ticket = moved
        if let match = record.ticket.recordMatches(answer) {
            record.recordMatch = match
        }
        store(record)
        log.info("The operator took a report: sent, \(openCount) open")
    }

    /// Fails the ticket of the report `id`, while the state map lets it fail.
    ///
    /// - Returns: Whether the ticket failed now.
    private func fail(_ id: Report.ID) -> Bool {
        guard var record = records[id],
              let failed = record.ticket.applying(ReportTicket.Update(
                number: record.ticket.number,
                state: .failed,
                date: now()
              ))
        else { return false }
        record.ticket = failed
        store(record)
        return true
    }
}
