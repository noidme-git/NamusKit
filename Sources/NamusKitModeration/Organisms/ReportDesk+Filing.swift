import Foundation
import NamusKitCore
import NamusKitSync

// Filing a report: its checks, the desk's limits, and its ticket and outbox item.
extension ReportDesk {
    /// Files `report`: checks it, keeps its ticket and sends it, and gives back the ticket, waiting to be sent, with
    /// its number. A repeat gets the ticket filed before, as it is now: the same report again, or one on the same
    /// subject for the same reason within ``Limits/sameReportWindow``, unless that one failed. A report whose reason
    /// is anonymous now goes marked ``Report/isAnonymous``, so it's sent anonymously whatever a later catalogue says.
    ///
    /// - Parameter report: What the person reports.
    /// - Throws: ``ModerationError/unknownReason`` for a reason the catalogue doesn't list for the subject's kind;
    ///   ``ModerationError/invalidReport`` for a report past ``Limits/report``, or with no details, blank ones counted
    ///   as none, for a reason that ``ReportCatalogue/Reason/requiresDetails``; ``ModerationError/listFull`` at
    ///   ``Limits/maximumOpenTickets``; ``ModerationError/rateLimited(retryAfter:)`` at
    ///   ``Limits/maximumReportsPerHour``; and ``ModerationError/storeFailed`` before the desk has started, or while a
    ///   data wipe erases what it holds.
    public func file(_ report: Report) async throws(ModerationError) -> ReportTicket {
        let catalogue = await catalogue()
        guard isLoaded else {
            log.warning("Asked to file a report before the tickets were read: refused")
            throw .storeFailed
        }
        guard !isWiping else {
            log.warning("Asked to file a report while a wipe erases the tickets: refused")
            throw .storeFailed
        }
        try check(report, against: catalogue)
        let hasAnonymousReason = catalogue.reasons.contains { $0.id == report.reasonID && $0.isAnonymous }
        var report = report
        report.isAnonymous = report.isAnonymous || hasAnonymousReason
        prune()
        let date = now()
        let kind = report.subject.kind.logPhrase
        if let ticket = repeatTicket(of: report, at: date) {
            log.info("A report on \(public: kind) repeats one filed before: its ticket stands")
            return ticket
        }
        try checkLimits(at: date)
        let payload: Data
        do {
            payload = try ReportTransport.payload(for: report)
        } catch {
            log.warning("Couldn't write a report on \(public: kind) to send: refused")
            throw .invalidReport
        }
        let ticket = ReportTicket(
            id: report.id,
            subject: report.subject,
            reasonID: report.reasonID,
            filedDate: date,
            recordDigest: report.recordDigest
        )
        try await queue(ticket, carrying: payload)
        log.info("Filed a report on \(public: kind): \(openCount) open")
        return ticket
    }

    /// Throws for a report whose reason the catalogue doesn't list for its subject's kind, that has no details for a
    /// reason that requires them, or that's past ``Limits/report``.
    private func check(_ report: Report, against catalogue: ReportCatalogue) throws(ModerationError) {
        let kind = report.subject.kind.logPhrase
        guard let reason = catalogue.reason(report.reasonID, for: report.subject.kind) else {
            log.warning("A report on \(public: kind) named a reason the catalogue doesn't list for it: refused")
            throw .unknownReason
        }
        guard !reason.requiresDetails || !report.details.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            log.warning("A report on \(public: kind) has no details for a reason that requires them: refused")
            throw .invalidReport
        }
        do {
            _ = try report.validated(limits: limits.report)
        } catch {
            log.warning("A report on \(public: kind) is past the limits of a report: refused")
            throw error
        }
    }

    /// The ticket a report repeats: the report's own, or one on its subject for its reason filed within the window
    /// that didn't fail.
    private func repeatTicket(of report: Report, at date: Date) -> ReportTicket? {
        if let record = records[report.id] {
            return record.ticket
        }
        let window = limits.sameReportWindow.timeInterval
        return records.values.map(\.ticket).filter { ticket in
            ticket.subject.id == report.subject.id
                && ticket.reasonID == report.reasonID
                && ticket.state != .failed
                && date.timeIntervalSince(ticket.filedDate) < window
        }.max { $0.filedDate < $1.filedDate }
    }

    /// Throws when another report would pass the open tickets' limit, or the hour's.
    private func checkLimits(at date: Date) throws(ModerationError) {
        guard openCount < limits.maximumOpenTickets else {
            log.warning("A report would pass the most open tickets, \(limits.maximumOpenTickets): refused")
            throw .listFull
        }
        let hour: TimeInterval = 3_600
        let recent = records.values.map(\.ticket.filedDate).filter { date.timeIntervalSince($0) < hour }
        guard recent.count < limits.maximumReportsPerHour else {
            let oldest = recent.min() ?? date
            log.warning("A report would pass the most reports an hour, \(limits.maximumReportsPerHour): it waits")
            throw .rateLimited(retryAfter: .seconds(oldest.timeIntervalSince(date) + hour))
        }
    }

    /// Keeps `ticket`, then adds its report's `payload` to the outbox: the ticket first, so a relaunch between the two
    /// finds a ticket whose report isn't on its way, and fails it.
    ///
    /// - Throws: ``ModerationError/storeFailed`` when a data wipe began while the report was added, and erases its
    ///   ticket: the report is taken back out, so it isn't sent.
    private func queue(_ ticket: ReportTicket, carrying payload: Data) async throws(ModerationError) {
        let item = Outbox.Item(
            id: ticket.id.rawValue,
            destination: ReportTransport.destination(for: ticket.id),
            payload: payload
        )
        let wipes = wipeCount
        store(Record(ticket: ticket))
        await outbox.add(item)
        guard wipeCount == wipes else {
            await outbox.cancel(item.id, to: item.destination)
            log.warning("A wipe began as a report was filed: it isn't sent")
            throw .storeFailed
        }
    }
}

extension ReportSubject.Kind {
    /// The kind with its article, for the log: "a person", "an item", "a message", "a photo or video".
    var logPhrase: String {
        switch self {
        case .person: "a person"
        case .item: "an item"
        case .message: "a message"
        case .media: "a photo or video"
        }
    }
}
