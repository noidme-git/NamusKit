import Foundation

/// What a person can do with a request between them and someone else, from its bar, its row or VoiceOver's actions.
///
/// The app passes a view the actions it supports, and the view offers each only where it applies to the request as
/// it stands (``RequestStatus``): sending where there's none or it ran out, accepting and declining one received,
/// withdrawing and reminding one sent. So the action the app is told is the one the person chose for the request they
/// saw.
///
/// ```swift
/// RequestActionBar(status: status, actions: [.send, .accept, .decline, .withdraw]) { action in
///     try await requests.perform(action, with: profile.id)
/// }
/// ```
public enum RequestAction: Sendable, Hashable, CaseIterable {
    /// Sends a request, or sends it again once it ran out.
    case send
    /// Accepts one received.
    case accept
    /// Declines one received, once the person confirms it.
    case decline
    /// Takes back one sent that waits for an answer.
    case withdraw
    /// Reminds the other person of one sent that waits for an answer.
    case remind

    /// Whether the action applies to a request that stands at `status`.
    func applies(to status: RequestStatus) -> Bool {
        switch self {
        case .send: status == .notSent || status == .expired
        case .accept, .decline: status == .received
        case .withdraw, .remind: status == .sent
        }
    }

    /// What choosing an action leads to.
    enum Tap: Hashable {
        /// Ask the person first: declining.
        case confirm
        /// Perform it at once.
        case run
    }

    /// What choosing the action leads to, from a bar, a row, a swipe or VoiceOver: declining asks first; the rest
    /// run at once.
    var tap: Tap {
        self == .decline ? .confirm : .run
    }

    /// "Decline this request?": the question a request's bar and row ask before declining.
    static var declineQuestion: LocalizedStringResource {
        LocalizedStringResource(
            "Decline this request?",
            bundle: #bundle,
            comment: """
                The title of the dialog that asks before declining a request another person sent, such as one to \
                connect, with the buttons Decline and Cancel. Neutral: never blames or shames either person.
                """
        )
    }

    /// The symbol a row's swipe button and its menu show beside the action's name.
    var systemImage: String {
        switch self {
        case .send: "paperplane"
        case .accept: "checkmark"
        case .decline: "xmark"
        case .withdraw: "arrow.uturn.backward"
        case .remind: "bell"
        }
    }

    /// What the action is called, on its button and among VoiceOver's actions, where the app gives no words of its
    /// own for sending.
    var title: LocalizedStringResource {
        switch self {
        case .send:
            LocalizedStringResource(
                "Send request",
                bundle: #bundle,
                comment: """
                    The button that sends a request to another person, such as a request to connect, where the app \
                    gives no words of its own.
                    """
            )
        case .accept:
            LocalizedStringResource(
                "Accept",
                bundle: #bundle,
                comment: "The button and action that accept a request another person sent, such as one to connect."
            )
        case .decline:
            LocalizedStringResource(
                "Decline",
                bundle: #bundle,
                comment: """
                    The button and action that decline a request another person sent, such as one to connect, and the \
                    button that confirms it. A neutral word: never one that blames or shames.
                    """
            )
        case .withdraw:
            LocalizedStringResource(
                "Withdraw",
                bundle: #bundle,
                comment: """
                    The button and action that take back a request the person sent, which still waits for an answer.
                    """
            )
        case .remind:
            LocalizedStringResource(
                "Remind",
                bundle: #bundle,
                comment: """
                    The button and action that remind another person of a request the person sent them, which still \
                    waits for an answer.
                    """
            )
        }
    }
}
