import NamusKitContacts
import NamusKitCore

/// Hands the requests and acceptances a model's actions make to the app's ``ContactMessageDelivery``, and logs how it
/// went, under the category of the model that owns it.
struct MessageHandoff: Sendable {
    let delivery: any ContactMessageDelivery
    let log: Log

    /// Hands `message`, made by `action`, over for delivery.
    ///
    /// - Throws: ``ContactsUIError/deliveryFailed`` when the delivery throws; the change the store made stays.
    func deliver(_ message: ContactMessage, after action: PersonAction) async throws(ContactsUIError) {
        let recipient = message.recipient.fingerprint
        do {
            try await delivery.deliver(message)
        } catch {
            log.error("""
                Couldn't hand over the message to \(redacted: recipient) for delivery, after trying to \
                \(public: action.rawValue) them: \(error)
                """)
            throw .deliveryFailed
        }
        log.debug("Handed over the message to \(redacted: recipient) for delivery")
    }
}
