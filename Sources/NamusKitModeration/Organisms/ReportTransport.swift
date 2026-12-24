import Foundation
import NamusKitCore
import NamusKitSync
import NamusKitWire

/// The way a ``ReportDesk``'s outbox carries reports to the operator: each item for a "report:" destination holds one
/// ``Report``, which it files with the ``ReportService``, and the operator's answer becomes the outbox's outcome.
///
/// It keeps what it accepts, as the operator stores the reports it takes, so the outbox never sends a report the
/// operator took again. It tells the desk through its ``Answer`` stream what the operator said of each report it took
/// or refused, so the desk moves the report's ticket and the outbox only sends. The operator's answer comes back to the
/// outbox as:
///
/// - an update: `.accepted`;
/// - ``ModerationError/rateLimited(retryAfter:)``: `.rateLimited(retryAfter:)`, so the report waits;
/// - ``ModerationError/unavailable``, or ``ModerationError/storeFailed`` from an adapter that can't read its own store
///   now: `.unavailable`, so the report is tried again;
/// - any other error, ``ModerationError/refused`` and ``ModerationError/duplicate`` among them: `.refused`, so the
///   report fails.
///
/// A payload it can't read is refused, and the desk told the report is invalid. It logs each send under
/// "moderation.transport", the outcome and the error's case alone: never the report, its identifier or its number.
final class ReportTransport: Outbox.Transport {
    /// What the operator said of a report the outbox handed over.
    enum Answer: Sendable, Hashable {
        /// The operator took the report with this identifier, and said this of it.
        case filed(Report.ID, ReportTicket.Update)
        /// The report with this identifier won't go: the operator refused it, or its payload can't be read.
        case refused(Report.ID, ModerationError)
    }

    /// What every destination this transport carries starts with.
    static let destinationPrefix = "report:"

    let service: any ReportService
    let log: Log
    private let continuation: AsyncStream<Answer>.Continuation

    /// Creates a transport, and the stream it tells its answers on.
    ///
    /// - Parameters:
    ///   - service: The operator's desk the reports go to.
    ///   - log: Where each send is written, under "moderation.transport".
    static func make(service: any ReportService, log: Log) -> (ReportTransport, AsyncStream<Answer>) {
        let (answers, continuation) = AsyncStream.makeStream(of: Answer.self)
        var log = log
        log.category = "moderation.transport"
        return (ReportTransport(service: service, log: log, continuation: continuation), answers)
    }

    private init(service: any ReportService, log: Log, continuation: AsyncStream<Answer>.Continuation) {
        self.service = service
        self.log = log
        self.continuation = continuation
    }

    deinit {
        continuation.finish()
    }

    /// The destination of the report with identifier `id`.
    static func destination(for id: Report.ID) -> String {
        destinationPrefix + id.rawValue
    }

    func canCarry(_ item: Outbox.Item) async -> Bool {
        item.destination.hasPrefix(Self.destinationPrefix)
    }

    func send(_ item: Outbox.Item) async -> Outbox.SendOutcome {
        guard let id = Report.ID(rawValue: item.id) else {
            log.error("Couldn't read a report's identifier: refused")
            return .refused
        }
        guard let report = Self.report(in: item.payload), report.id == id else {
            log.error("Couldn't read a report to send: refused")
            continuation.yield(.refused(id, .invalidReport))
            return .refused
        }
        do throws(ModerationError) {
            let update = try await service.file(report)
            log.info("Sent a report: accepted, \(public: update.state.rawValue)")
            continuation.yield(.filed(id, update))
            return .accepted
        } catch .rateLimited(let retryAfter) {
            log.warning("Sent a report: rate limited, so it waits")
            return .rateLimited(retryAfter: retryAfter)
        } catch let error where error == .unavailable || error == .storeFailed {
            log.warning("Sent a report: \(error), so it's tried again")
            return .unavailable
        } catch {
            log.warning("Sent a report: refused, \(error)")
            continuation.yield(.refused(id, error))
            return .refused
        }
    }

    // MARK: Payloads

    /// `report` as an outbox item carries it: version 1 of the payload's envelope, then the report as JSON.
    ///
    /// - Throws: An `EncodingError` for a report JSON can't hold, such as one whose link isn't valid text.
    static func payload(for report: Report) throws -> Data {
        try format.encode(JSONEncoder().encode(report), version: .first)
    }

    /// The report an item's payload holds; nil for a payload that isn't one, or one in a version this kit doesn't read.
    static func report(in payload: Data) -> Report? {
        guard case .known(.first, let json)? = try? format.decode(payload) else { return nil }
        return try? JSONDecoder().decode(Report.self, from: json)
    }

    /// The envelope a payload is written in.
    private static var format: EnvelopeFormat<PayloadVersion> {
        EnvelopeFormat()
    }
}

/// The versions of a report's payload. A new one comes only when the newest can't hold a report.
private enum PayloadVersion: UInt8 {
    /// The report as JSON.
    case first = 1
}
