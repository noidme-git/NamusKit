import Foundation
import NamusKitCore
import NamusKitSync

// What the operator says of the tickets, appeals, what it answers the reports sent, and what the outbox gives up on.
extension ReportDesk {
    /// The most updates kept while the tickets haven't been read yet.
    static let earlyUpdateLimit = 256

    /// Applies what the operator says of a ticket, from wherever the app hears from the operator.
    ///
    /// The ticket moves as ``ReportTicket/applying(_:)`` allows, in the order of the updates' dates, so an update
    /// that comes before the one it follows, such as a decision before its acknowledgement, waits for it. A copy of
    /// an update applied, one dated before the last applied that can't apply, or one for a ticket the desk doesn't
    /// hold, is ignored and counted in the log. The digest an update gives is matched against the ticket's, for
    /// ``recordMatches(_:)``. An update that comes before ``start()`` has read the tickets waits for it.
    ///
    /// - Parameter update: What the operator says of a ticket.
    public func receive(_ update: ReportTicket.Update) {
        guard isLoaded else {
            guard earlyUpdates.count < Self.earlyUpdateLimit else {
                ignoredUpdateCount += 1
                log.warning("An update came before the tickets were read, past the most kept: ignored")
                return
            }
            earlyUpdates.append(update)
            log.debug("An update came before the tickets were read: it waits for them")
            return
        }
        guard var record = record(numbered: update.number) else {
            ignoredUpdateCount += 1
            log.notice("Ignored an update for a ticket the desk doesn't hold: \(ignoredUpdateCount) ignored")
            return
        }
        let before = record
        let dropped = record.take(update)
        if dropped > 0 {
            ignoredUpdateCount += dropped
            log.notice("""
                Ignored \(dropped) updates that came again or that the states refuse: \(ignoredUpdateCount) ignored
                """)
        }
        guard record != before else { return }
        store(record)
        if record.ticket.state != before.ticket.state {
            log.info("""
                A ticket moved from \(public: before.ticket.state.rawValue) to \(public: record.ticket.state.rawValue)
                """)
        } else if record.heldUpdates.count > before.heldUpdates.count {
            log.debug("An update waits for the ones before it: \(record.heldUpdates.count) waiting")
        }
    }

    // MARK: Appeals

    /// Appeals the decision on the ticket `number` with the person's statement, and moves the ticket to
    /// ``ReportTicket/State/appealed``, its decision's appeal pending, once the operator takes it.
    ///
    /// - Parameters:
    ///   - number: The ticket's number.
    ///   - statement: Why the person appeals, in their own words; within ``Limits/report``'s details.
    /// - Throws: ``ModerationError/refused`` for a ticket the desk doesn't hold, one not decided, or one whose
    ///   decision's appeal isn't open now, its deadline passed among them, all before anything is sent;
    ///   ``ModerationError/invalidReport`` for a statement too long; ``ModerationError/duplicate`` while an appeal of
    ///   the ticket is on its way; ``ModerationError/storeFailed`` before the desk has started; and what the service
    ///   throws, the ticket left as it was.
    public func appeal(_ number: ReportTicket.Number, statement: String) async throws(ModerationError) {
        guard isLoaded else {
            log.warning("Asked to appeal before the tickets were read: refused")
            throw .storeFailed
        }
        guard let record = record(numbered: number) else {
            log.warning("Asked to appeal a ticket the desk doesn't hold: refused")
            throw .refused
        }
        let id = record.ticket.id
        guard record.ticket.state == .decided, record.ticket.decision?.appeal?.isOpen(at: now()) == true else {
            let state = record.ticket.state.rawValue
            log.warning("Asked to appeal a \(public: state) ticket whose decision takes no appeal now: refused")
            throw .refused
        }
        guard statement.count <= limits.report.maximumDetailsLength else {
            log.warning("An appeal's statement is past the limits of a report: refused")
            throw .invalidReport
        }
        guard appealing.insert(id).inserted else {
            log.warning("Asked to appeal a ticket whose appeal is on its way: refused")
            throw .duplicate
        }
        defer { appealing.remove(id) }
        do {
            try await service.appeal(number, statement: statement)
        } catch {
            log.warning("Couldn't appeal a decision: \(error)")
            throw error
        }
        guard var current = records[id],
              let moved = current.ticket.applying(ReportTicket.Update(number: number, state: .appealed, date: now()))
        else {
            log.notice("A ticket moved while its appeal was sent: it stays as it is")
            return
        }
        current.ticket = moved
        current.ticket.decision?.appeal?.state = .pending
        store(current)
        log.info("Appealed a decision: the ticket is appealed")
    }

    /// Applies the updates that came before the tickets were read, in the order of their dates.
    func applyEarlyUpdates() {
        let early = earlyUpdates.sorted { $0.date < $1.date }
        earlyUpdates = []
        for update in early {
            receive(update)
        }
    }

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
            if move(id, to: .failed) {
                log.warning("The operator refused a report, \(error): it failed")
            }
        }
    }

    /// Fails the waiting report of a ticket the outbox gave up on by itself: it expired, or the outbox refused it. A
    /// report the operator took never fails by the outbox, even when a copy stayed in it, as across a relaunch.
    private func handle(_ update: Outbox.Update) {
        guard case .failed(let reason) = update.state,
              update.destination.hasPrefix(ReportTransport.destinationPrefix),
              let id = Report.ID(rawValue: update.id),
              records[id]?.ticket.state == .waiting
        else { return }
        let why = switch reason {
        case .expired: "it expired"
        case .refused: "it was refused"
        case .evicted: "it was pushed out"
        }
        if move(id, to: .failed) {
            log.warning("The outbox gave up on a report, as \(public: why): it failed")
        }
    }

    /// Moves the ticket of the report `id` to sent, as the operator's `answer` dates it, and takes in the rest of
    /// what the answer says: a due date, a digest, or a state beyond sent.
    private func accept(_ id: Report.ID, answer: ReportTicket.Update) {
        guard var record = records[id] else {
            log.notice("The operator took a report the desk no longer holds")
            return
        }
        let isOurs = answer.number == record.ticket.number
        if !isOurs {
            log.warning("The operator took a report and answered for another ticket: only the taking counts")
        }
        if record.ticket.state == .waiting {
            let sent = ReportTicket.Update(
                number: record.ticket.number,
                state: .sent,
                date: answer.date,
                dueDate: isOurs ? answer.dueDate : nil
            )
            record.ticket = record.ticket.applying(sent) ?? record.ticket
            record.operatorDate = answer.date
            log.info("The operator took a report: sent, \(openCount) open")
        }
        if isOurs {
            if answer.state == .sent {
                record.recordMatch = record.ticket.recordMatches(answer) ?? record.recordMatch
                record.appliedUpdates.append(answer)
                ignoredUpdateCount += record.applyHeldUpdates()
            } else {
                ignoredUpdateCount += record.take(answer)
            }
        }
        store(record)
    }

    /// Moves the ticket of the report `id` to `state` by the desk's own word, dated now, while the state map allows
    /// it: sent when the outbox says the operator took it, failed when it won't go.
    ///
    /// - Returns: Whether the ticket moved.
    @discardableResult
    func move(_ id: Report.ID, to state: ReportTicket.State) -> Bool {
        guard var record = records[id],
              let moved = record.ticket.applying(ReportTicket.Update(
                number: record.ticket.number,
                state: state,
                date: now()
              ))
        else { return false }
        record.ticket = moved
        store(record)
        return true
    }
}

extension ReportDesk.Record {
    /// The most updates a ticket keeps waiting for their turn, and keeps as applied.
    static let keptUpdateCount = 8

    /// Takes the operator's `update` of this ticket: matches its digest, then applies it, with those held before it,
    /// in the order of their dates, as the state map allows, holding it when it comes before its turn.
    ///
    /// - Returns: How many updates were dropped: a copy of one applied or held, and those ``applyHeldUpdates()``
    ///   drops.
    mutating func take(_ update: ReportTicket.Update) -> Int {
        if let match = ticket.recordMatches(update) {
            recordMatch = match
        }
        guard !appliedUpdates.contains(update), !heldUpdates.contains(update) else { return 1 }
        heldUpdates.append(update)
        return applyHeldUpdates()
    }

    /// Applies the held updates the state map allows, the earliest first, until none applies; then drops those that
    /// can't apply later: one dated before the last applied, all of them once the ticket has ended, and the latest
    /// past ``keptUpdateCount``. One dated as the last applied waits, as an operator's quick moves share a second.
    ///
    /// - Returns: How many updates were dropped.
    mutating func applyHeldUpdates() -> Int {
        while let (index, moved) = nextHeldUpdate() {
            let update = heldUpdates.remove(at: index)
            ticket = moved
            operatorDate = update.date
            appliedUpdates = Array((appliedUpdates + [update]).suffix(Self.keptUpdateCount))
        }
        let count = heldUpdates.count
        if ticket.state.isEnd {
            heldUpdates = []
        } else {
            heldUpdates.removeAll { held in operatorDate.map { held.date < $0 } ?? false }
            heldUpdates = Array(heldUpdates.sorted { $0.date < $1.date }.prefix(Self.keptUpdateCount))
        }
        return count - heldUpdates.count
    }

    /// The earliest held update that applies now, dated no earlier than the last applied, with the ticket it leaves.
    private func nextHeldUpdate() -> (index: Int, ticket: ReportTicket)? {
        let order = heldUpdates.indices.sorted { (heldUpdates[$0].date, $0) < (heldUpdates[$1].date, $1) }
        for index in order {
            let update = heldUpdates[index]
            guard operatorDate.map({ update.date >= $0 }) ?? true, let moved = ticket.applying(update) else { continue }
            return (index, moved)
        }
        return nil
    }
}
