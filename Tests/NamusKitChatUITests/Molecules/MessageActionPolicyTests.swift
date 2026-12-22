import Foundation
import NamusKitChatUI
import NamusKitMessaging
import NamusKitSync
import Testing

/// Which actions each kind of message allows, and when the edit and deletion windows close.
struct MessageActionPolicyTests {
    let policy = MessageActionPolicy()
    let photo = Message.Attachment(reference: "p", contentType: "image/jpeg")

    @Test("Someone else's message can be replied to, reacted to, copied, forwarded and removed")
    func incomingMessage() {
        #expect(policy.actions(for: incoming("Hi"), in: chat, at: at(0)) == [.reply, .react, .copy, .forward, .remove])
    }

    @Test("A message with no words can't be copied")
    func noWordsNoCopy() {
        let actions = policy.actions(for: incoming(" ", attachments: [photo]), in: chat, at: at(0))
        #expect(actions == [.reply, .react, .forward, .remove])
    }

    @Test("The person's delivered message allows everything but resend")
    func ownDelivered() {
        let actions = policy.actions(for: outgoing("Hi", state: .delivered), in: chat, at: at(60))
        #expect(actions == [.reply, .react, .copy, .forward, .edit, .info, .delete, .remove])
    }

    @Test(
        "An edit waits until the message has left the device",
        arguments: [
            (DeliveryState.queued, false),
            (.sending, false),
            (.accepted, true),
            (.delivered, true),
            (.read, true),
            (.failed(.refused), false)
        ]
    )
    func editNeedsTheMessageToHaveLeft(state: DeliveryState, allowsEdit: Bool) {
        #expect(policy.allows(.edit, for: outgoing("Hi", state: state), in: chat, at: at(0)) == allowsEdit)
    }

    @Test("The edit window is 15 minutes by default, and ends after its last moment")
    func editWindow() {
        let message = outgoing("Hi", at: 0)
        #expect(policy.allows(.edit, for: message, in: chat, at: at(15 * 60)))
        #expect(!policy.allows(.edit, for: message, in: chat, at: at(15 * 60 + 1)))
        #expect(MessageActionPolicy(editWindow: nil).allows(.edit, for: message, in: chat, at: at(86_400 * 365)))
    }

    @Test("A message dated ahead of the clock is within both windows")
    func clockAhead() {
        let policy = MessageActionPolicy(editWindow: .seconds(60), deletionWindow: .seconds(60))
        let message = outgoing("Hi", at: 3_600)
        #expect(policy.allows(.edit, for: message, in: chat, at: at(0)))
        #expect(policy.allows(.delete, for: message, in: chat, at: at(0)))
    }

    @Test("Deleting for everyone has no window by default, and the one set closes it")
    func deletionWindow() {
        let message = outgoing("Hi", at: 0)
        #expect(policy.allows(.delete, for: message, in: chat, at: at(86_400 * 30)))
        let limited = MessageActionPolicy(deletionWindow: .seconds(48 * 3_600))
        #expect(limited.allows(.delete, for: message, in: chat, at: at(48 * 3_600)))
        #expect(!limited.allows(.delete, for: message, in: chat, at: at(48 * 3_600 + 1)))
    }

    @Test("Only the person's own message can be edited, deleted for everyone, retried or shown with its info")
    func ownActionsOnly() {
        let message = incoming("Hi")
        for action in [MessageAction.edit, .delete, .resend, .info] {
            #expect(!policy.allows(action, for: message, in: chat, at: at(0)))
        }
    }

    @Test("A message with files and no words can't be edited")
    func noWordsNoEdit() {
        #expect(!policy.allows(.edit, for: outgoing("", attachments: [photo]), in: chat, at: at(0)))
        #expect(policy.allows(.edit, for: outgoing("Caption", attachments: [photo]), in: chat, at: at(0)))
    }

    @Test("A failed message can be retried, deleted and removed, not replied to or reacted to")
    func failedMessage() {
        let actions = policy.actions(for: outgoing("Hi", state: .failed(.expired)), in: chat, at: at(0))
        #expect(actions == [.copy, .forward, .info, .resend, .delete, .remove])
    }

    @Test("A group message that failed for one member can be retried")
    func groupFailure() {
        var message = outgoing("Hi", in: team, state: .delivered)
        message.deliveryStates[ravi.fingerprint] = .failed(.refused)
        #expect(policy.allows(.resend, for: message, in: team, at: at(0)))
    }

    @Test("A deleted message can only be removed")
    func deletedMessage() {
        #expect(policy.actions(for: outgoing("", isDeleted: true), in: chat, at: at(0)) == [.remove])
        #expect(policy.actions(for: incoming("", isDeleted: true), in: chat, at: at(0)) == [.remove])
    }

    @Test("In a request, nothing answers the stranger: only copy, forward and remove")
    func request() {
        let request = Conversation(with: asha.publicIdentity, isRequest: true)
        #expect(policy.actions(for: incoming("Hi"), in: request, at: at(0)) == [.copy, .forward, .remove])
        #expect(policy.actions(for: incoming("", attachments: [photo]), in: request, at: at(0)) == [.forward, .remove])
        #expect(!policy.allowsSending(in: request))
        #expect(policy.allowsSending(in: chat))
    }

    @Test("A policy that allows answering requests treats a request as any conversation")
    func answeringRequests() {
        let open = MessageActionPolicy(allowsAnsweringRequests: true)
        let request = Conversation(with: asha.publicIdentity, isRequest: true)
        #expect(open.allowsSending(in: request))
        #expect(open.actions(for: incoming("Hi"), in: request, at: at(0)) == [.reply, .react, .copy, .forward, .remove])
    }

    @Test("The actions come in the order a menu lists them")
    func order() {
        let actions = policy.actions(for: outgoing("Hi"), in: chat, at: at(0))
        #expect(actions == MessageAction.allCases.filter(actions.contains))
    }
}
