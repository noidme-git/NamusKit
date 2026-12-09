import NamusKitContacts

/// Where the screens hand the requests and acceptances a contact store makes, for the app to deliver over its
/// transport.
///
/// A `ContactStore` never sends anything itself: accepting a request, opening an invite and asking someone each make
/// a `ContactMessage` for its recipient. The screen models hand each one here as soon as the store has saved the
/// change, so the app can put it in its outbox or send it at once.
///
/// ```swift
/// struct Outbox: ContactMessageDelivery {
///     let transport: Transport
///
///     func deliver(_ message: ContactMessage) async throws {
///         try await transport.send(message.data, to: message.recipient)
///     }
/// }
/// ```
///
/// When delivery throws, the change stays made and the model throws ``ContactsUIError/deliveryFailed``. Asking again
/// sends the same request again, and a contact who asks again gets the acceptance from the store.
public protocol ContactMessageDelivery: Sendable {
    /// Delivers `message` to its ``NamusKitContacts/ContactMessage/recipient``, or hands it to whatever will.
    ///
    /// - Throws: Whatever stops the app taking the message, such as a full outbox.
    func deliver(_ message: ContactMessage) async throws
}
