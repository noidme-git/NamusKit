/// An operator's report desk as the device reaches it: the catalogue of reasons it takes reports for, filing a report,
/// and appealing a decision.
///
/// It's the one seam between the kit and a backend, neutral of any: an adapter carries the calls over a protocol of
/// its own, such as a relay network or an HTTP API, and ``InMemoryReportService`` answers them in memory for tests and
/// previews. ``ReportDesk`` calls it, so an app hands its adapter to the desk rather than calling it itself.
///
/// ```swift
/// let desk = ReportDesk(service: OperatorService(client: client), catalogueSource: { await catalogues.latest() },
///                       store: store, log: log)
/// ```
///
/// What a report carries is the person's own: an adapter sends it only to the operator, and logs none of it.
public protocol ReportService: Sendable {
    /// The operator's catalogue of reasons, as it publishes it now.
    ///
    /// - Throws: ``ModerationError/unavailable`` when the operator can't be reached, or another ``ModerationError``
    ///   for a catalogue it can't read.
    func catalogue() async throws(ModerationError) -> ReportCatalogue

    /// Hands `report` to the operator, and gives back what the operator says of it: its number, at least
    /// ``ReportTicket/State/sent``, with the due date and record digest when the operator gives them at once.
    ///
    /// It's idempotent by the report's identifier: a report filed again, as when an answer was lost, gives the same
    /// answer and makes no second report.
    ///
    /// - Throws: ``ModerationError/refused`` when the operator won't take it, ``ModerationError/duplicate`` when it
    ///   holds the report already under another identifier, ``ModerationError/rateLimited(retryAfter:)`` when it asks
    ///   for fewer reports, and ``ModerationError/unavailable`` when it can't be reached.
    func file(_ report: Report) async throws(ModerationError) -> ReportTicket.Update

    /// Appeals the decision on the ticket `number`, with the person's statement, which is their own words.
    ///
    /// - Throws: ``ModerationError/refused`` when the operator won't take the appeal, as after its deadline,
    ///   ``ModerationError/rateLimited(retryAfter:)`` and ``ModerationError/unavailable`` as for filing.
    func appeal(_ number: ReportTicket.Number, statement: String) async throws(ModerationError)
}
