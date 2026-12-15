/// Where something people asked for stands: done, failed, or not settled yet, such as a payment, an order, a report,
/// a request or an account's deletion.
///
/// The app works it out, from its server's answer, and hands it to an ``OutcomeTemplate``, which shows it with a
/// symbol of its own shape and name, so no status shows by colour alone. Keep a payment ``pending`` until the app
/// knows: the template never shows success before the app says so.
///
/// ```swift
/// OutcomeTemplate(payment.title, status: payment.isConfirmed ? .success : .pending)
/// ```
public enum OutcomeStatus: Sendable, Hashable, CaseIterable {
    /// It went through: the payment was taken, the order placed, the report sent.
    case success
    /// It didn't go through.
    case failure
    /// It isn't settled yet, such as a payment the bank is still checking.
    case pending
}
