import Foundation
import NamusKitChatUI
import NamusKitUI
import Testing

/// Which actions each kind of message allows, and when the edit and deletion windows close.
struct MessageActionPolicyTests {
    let policy = MessageActionPolicy()
    let photo = MessageRecord.Attachment(reference: "p", contentType: "image/jpeg")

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
        let actions = policy.actions(for: outgoing("Hi", status: .delivered), in: chat, at: at(60))
        #expect(actions == [.reply, .react, .copy, .forward, .edit, .info, .delete, .remove])
    }

    @Test("A message with a part offers no edit, which would change its words alone, and everything else as before")
    func partMessagesOfferNoEdit() {
        var message = outgoing("Item 5", status: .delivered)
        message.body.part = sharedItem
        let actions = policy.actions(for: message, in: chat, at: at(60))
        #expect(actions == [.reply, .react, .copy, .forward, .info, .delete, .remove])
        #expect(!policy.allows(.edit, for: message, in: chat, at: at(60)))
    }

    @Test("An offer step offers no edit or delete for everyone, which would rewrite the offer on both sides")
    func offerStepsOfferNoEditOrDelete() {
        let make = offerStep(.make, 500, by: you, at: 0)
        let actions = policy.actions(for: make, in: chat, at: at(60))
        #expect(actions == [.reply, .react, .copy, .forward, .info, .remove])
        #expect(!policy.allows(.edit, for: make, in: chat, at: at(60)))
        #expect(!policy.allows(.delete, for: make, in: chat, at: at(60)))
    }

    @Test("A failed offer step offers no resend: its card reopens and answers again, so no second answer follows")
    func failedOfferStepsOfferNoResend() {
        var counter = offerStep(.counter, 450, by: you, at: 0)
        counter.status = .failed
        #expect(policy.actions(for: counter, in: chat, at: at(60)) == [.copy, .forward, .info, .remove])
        #expect(!policy.allows(.resend, for: counter, in: chat, at: at(60)))
    }

    @Test("In a group, a failed offer step offers resend: it may have reached some, and goes again to those it missed")
    func failedOfferStepsInAGroupOfferResend() {
        var counter = offerStep(.counter, 450, by: you, at: 0, in: team.id)
        counter.status = .failed
        #expect(policy.actions(for: counter, in: team, at: at(60)) == [.copy, .forward, .info, .resend, .remove])
        #expect(policy.allows(.resend, for: counter, in: team, at: at(60)))
    }

    @Test(
        "An edit waits until the message has left the device",
        arguments: [
            (DeliveryStatus.pending, false),
            (.sent, true),
            (.delivered, true),
            (.read, true),
            (.failed, false)
        ]
    )
    func editNeedsTheMessageToHaveLeft(status: DeliveryStatus, allowsEdit: Bool) {
        #expect(policy.allows(.edit, for: outgoing("Hi", status: status), in: chat, at: at(0)) == allowsEdit)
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
        let actions = policy.actions(for: outgoing("Hi", status: .failed), in: chat, at: at(0))
        #expect(actions == [.copy, .forward, .info, .resend, .delete, .remove])
    }

    @Test("A group message that failed can be retried")
    func groupFailure() {
        #expect(policy.allows(.resend, for: outgoing("Hi", in: team, status: .failed), in: team, at: at(0)))
    }

    @Test("A deleted message can only be removed")
    func deletedMessage() {
        #expect(policy.actions(for: outgoing("", isDeleted: true), in: chat, at: at(0)) == [.remove])
        #expect(policy.actions(for: incoming("", isDeleted: true), in: chat, at: at(0)) == [.remove])
    }

    @Test("In a request, nothing answers the stranger: only copy, forward and remove")
    func request() {
        let request = ConversationRecord(id: chat.id, kind: .direct, person: asha.id, isRequest: true)
        #expect(policy.actions(for: incoming("Hi"), in: request, at: at(0)) == [.copy, .forward, .remove])
        #expect(policy.actions(for: incoming("", attachments: [photo]), in: request, at: at(0)) == [.forward, .remove])
        #expect(!policy.allowsSending(in: request))
        #expect(policy.allowsSending(in: chat))
    }

    @Test("A policy that allows answering requests treats a request as any conversation")
    func answeringRequests() {
        let open = MessageActionPolicy(allowsAnsweringRequests: true)
        let request = ConversationRecord(id: chat.id, kind: .direct, person: asha.id, isRequest: true)
        #expect(open.allowsSending(in: request))
        #expect(open.actions(for: incoming("Hi"), in: request, at: at(0)) == [.reply, .react, .copy, .forward, .remove])
    }

    @Test("The actions come in the order a menu lists them")
    func order() {
        let actions = policy.actions(for: outgoing("Hi"), in: chat, at: at(0))
        #expect(actions == MessageAction.allCases.filter(actions.contains))
    }
}
