extension ReportTicket.State {
    /// Whether a ticket in this state may move to `next`: the one map of states the device and the operator both keep,
    /// so each refuses the same moves.
    ///
    /// A report waits to be sent, is sent, is acknowledged and is decided; a decision may be appealed and decided
    /// again, or closed. A report the operator refuses, or takes for a copy of another, fails while it's waiting or
    /// just sent, and filing it again makes a new report, with a new identifier and number. Every other move is
    /// refused, a state to itself among them, so an update the operator sends twice changes nothing the second time.
    /// Closed and failed are the end. Pure value code: it doesn't log.
    ///
    /// - Parameter next: The state to move to.
    public func canMove(to next: ReportTicket.State) -> Bool {
        switch (self, next) {
        case (.waiting, .sent), (.sent, .acknowledged), (.acknowledged, .decided),
             (.decided, .appealed), (.appealed, .decided), (.decided, .closed),
             (.waiting, .failed), (.sent, .failed):
            true
        default:
            false
        }
    }
}

extension ReportTicket {
    /// The ticket as `update` leaves it, or nil when the update is another ticket's or moves it along a move
    /// ``State/canMove(to:)`` refuses.
    ///
    /// The ticket keeps its identifier and number, and takes the update's state. Acknowledging records the update's
    /// date as ``acknowledgedDate``. A due date or a decision the update gives replaces the ticket's, and one it leaves
    /// out keeps the ticket's, so an appeal keeps the decision appealed until a new one comes. Pure value code: it
    /// doesn't log.
    ///
    /// - Parameter update: What the operator says about a ticket.
    public func applying(_ update: Update) -> ReportTicket? {
        guard update.number == number, state.canMove(to: update.state) else { return nil }
        var ticket = self
        ticket.state = update.state
        if update.state == .acknowledged {
            ticket.acknowledgedDate = update.date
        }
        if let dueDate = update.dueDate {
            ticket.dueDate = dueDate
        }
        if let decision = update.decision {
            ticket.decision = decision
        }
        return ticket
    }
}
