import Foundation
import NamusKitCore
import NamusKitWire

// The tickets the desk keeps, and the one file they're kept in.
extension ReportDesk {
    /// A ticket as the desk keeps it, with what it knows of the operator's word on it.
    struct Record: Sendable, Hashable, Codable {
        /// The ticket.
        var ticket: ReportTicket
        /// Whether the digest the operator gave last matched the ticket's; nil until an update gave one.
        var recordMatch: Bool?
        /// The date of the operator's latest update applied to the ticket, which later ones are ordered against; nil
        /// until one is applied.
        var operatorDate: Date?
        /// The operator's latest updates applied to the ticket, so a copy that comes again changes nothing.
        var appliedUpdates: [ReportTicket.Update] = []
        /// The operator's updates that came before their turn, waiting for the ones the state map needs first.
        var heldUpdates: [ReportTicket.Update] = []
        /// When the ticket closed or failed, on the device's clock; nil while it's open.
        var endDate: Date?
    }

    // MARK: Reading and keeping

    /// Reads the tickets the desk keeps. A file in a newer version is left as it is, and nothing is written over it
    /// in this run; one that can't be read is removed.
    ///
    /// - Throws: The store's error when the file can't be read now, or one that can't be read can't be removed.
    func load() throws {
        switch try files.load() {
        case .records(let kept)?:
            records = Dictionary(kept.map { ($0.ticket.id, $0) }) { _, later in later }
        case .newer(let version)?:
            records = [:]
            isHeldBack = true
            log.notice("""
                The tickets are in version \(version), newer than the kit reads: they're left as they are, and the \
                tickets of this run aren't kept
                """)
        case .malformed?:
            records = [:]
            log.warning("Couldn't read the tickets: removed")
            try files.remove()
        case nil:
            records = [:]
        }
        isLoaded = true
    }

    /// Keeps the tickets for the next launch, unless the file is in a newer version, which stays as it is.
    func save() {
        guard !isHeldBack else {
            log.debug("Left the tickets file in its newer version as it is")
            return
        }
        do {
            try files.save(records.values)
        } catch {
            log.error("Couldn't keep the tickets for the next launch: \(error)")
        }
    }
}

extension ReportDesk {
    /// Forgets the tickets that closed or failed ``Limits/keepClosedTickets`` ago or more.
    func prune() {
        let date = now()
        let keep = limits.keepClosedTickets.timeInterval
        let ended = records.values.filter { record in
            record.endDate.map { date.timeIntervalSince($0) >= keep } ?? false
        }
        guard !ended.isEmpty else { return }
        for record in ended {
            records[record.ticket.id] = nil
        }
        save()
        log.info("Forgot \(ended.count) tickets that ended long enough ago: \(records.count) kept")
    }

    /// Brings the tickets in line with the outbox after a relaunch, for what happened between keeping a ticket and
    /// hearing of its report: a waiting ticket whose report the outbox took is sent, one whose report it gave up on
    /// or no longer holds fails, and a report still in the outbox whose ticket moved on leaves it.
    func reconcileTickets() async {
        for id in Array(records.keys) {
            let destination = ReportTransport.destination(for: id)
            let state = await outbox.state(of: id.rawValue, to: destination)
            guard let record = records[id] else { continue }
            switch (record.ticket.state, state) {
            case (.waiting, .accepted?), (.waiting, .delivered?), (.waiting, .read?):
                move(id, to: .sent)
                await outbox.acknowledge(id.rawValue, from: destination, as: .delivered)
                log.notice("A report the operator took before the relaunch is sent")
            case (.waiting, .failed?), (.waiting, nil):
                move(id, to: .failed)
                log.warning("A report the outbox no longer holds failed")
            case (.waiting, _), (_, nil), (_, .failed?), (_, .delivered?), (_, .read?):
                break
            case (_, .queued?), (_, .sending?), (_, .accepted?):
                await outbox.acknowledge(id.rawValue, from: destination, as: .delivered)
                log.notice("A report whose ticket moved on left the outbox")
            }
        }
    }
}

/// The file a ``ReportDesk`` keeps its tickets in: version 1 of a Wire envelope, then the tickets as JSON. It doesn't
/// log: the desk logs what each read means.
struct TicketFile: Sendable {
    /// What the file held.
    enum Loaded {
        /// The tickets, read.
        case records([ReportDesk.Record])
        /// A version newer than this kit reads, to leave as it is for a version that reads it.
        case newer(version: UInt64)
        /// Bytes this kit can't read, nor will a later version.
        case malformed
    }

    /// The tickets as the file's JSON holds them.
    private struct Contents: Codable {
        var tickets: [ReportDesk.Record]
    }

    let store: any FileStore
    let directory: String

    /// The path of the tickets file.
    var path: String {
        "\(directory)/tickets"
    }

    /// What the file holds; nil when there's none.
    ///
    /// - Throws: The store's error when the file can't be read now, as before the device's first unlock.
    func load() throws -> Loaded? {
        guard let data = try store.load(path) else { return nil }
        switch try? Self.format.decode(data) {
        case .known(.first, let json)?:
            guard let contents = try? JSONDecoder().decode(Contents.self, from: json) else { return .malformed }
            return .records(contents.tickets)
        case .unknown(let version, _)? where version > UInt64(TicketFileVersion.first.rawValue):
            return .newer(version: version)
        default:
            return .malformed
        }
    }

    /// Saves `records`, replacing what the file held, in the order they were filed.
    ///
    /// - Throws: The store's error, or an `EncodingError` for a ticket JSON can't hold.
    func save(_ records: some Collection<ReportDesk.Record>) throws {
        let sorted = records.sorted {
            ($0.ticket.filedDate, $0.ticket.id.rawValue) < ($1.ticket.filedDate, $1.ticket.id.rawValue)
        }
        let json = try JSONEncoder().encode(Contents(tickets: sorted))
        try store.save(Self.format.encode(json, version: .first), to: path)
    }

    /// Removes the file; nothing happens when there's none.
    func remove() throws {
        try store.remove(path)
    }

    private static var format: EnvelopeFormat<TicketFileVersion> {
        EnvelopeFormat()
    }
}

/// The versions of the tickets file. A new one comes only when the newest can't hold the tickets.
private enum TicketFileVersion: UInt8 {
    /// The tickets as JSON.
    case first = 1
}
