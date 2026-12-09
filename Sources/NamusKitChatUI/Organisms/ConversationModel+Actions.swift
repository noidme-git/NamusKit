import Foundation
import NamusKitCore
import NamusKitMessaging

extension ConversationModel {
    // MARK: What a message allows

    /// The actions the message with `id` allows now, in the order its menu lists them; none for a message the
    /// timeline doesn't show.
    public func actions(for id: Message.ID) -> [MessageAction] {
        guard let message = message(id), let conversation else {
            log.debug("Message \(redacted: id) isn't shown: no actions")
            return []
        }
        let actions = actionPolicy.actions(for: message, in: conversation, at: now())
        log.debug("Message \(redacted: id) allows \(actions.count) actions")
        return actions
    }

    // MARK: Composing

    /// Starts a reply to the message with `id`: the composer quotes it, and ``send()`` sends the draft as its reply.
    ///
    /// An edit under way ends first, giving back the draft from before it.
    public func reply(to id: Message.ID) {
        guard let message = allowedMessage(id, for: .reply) else { return }
        if case .edit = composerMode {
            endReplyOrEdit()
        }
        composerMode = .reply(id, quote: composerQuote(of: message))
        log.info("Replying to \(redacted: id)")
    }

    /// Starts editing the message with `id`, which the person sent: the draft becomes its words, the composer quotes
    /// it, and ``send()`` saves the new words.
    ///
    /// The draft from before is kept, and given back when the edit ends.
    public func startEditing(_ id: Message.ID) {
        guard let message = allowedMessage(id, for: .edit) else { return }
        if case .edit = composerMode {
            // Moving from one edit to another keeps the draft from before the first.
        } else {
            draftBeforeEditing = draft
        }
        draft = message.body.text
        composerMode = .edit(id, quote: composerQuote(of: message))
        log.info("Editing \(redacted: id)")
    }

    /// Ends a reply or an edit without sending: an edit gives back the draft from before it.
    public func cancelReplyOrEdit() {
        switch composerMode {
        case .newMessage:
            log.debug("Neither replying nor editing: nothing to cancel")
        case .reply(let id, _):
            endReplyOrEdit()
            log.info("Cancelled the reply to \(redacted: id)")
        case .edit(let id, _):
            endReplyOrEdit()
            log.info("Cancelled editing \(redacted: id)")
        }
    }

    /// Ends a reply or an edit, giving back the draft from before an edit.
    func endReplyOrEdit() {
        if case .edit = composerMode {
            draft = draftBeforeEditing ?? ""
        }
        draftBeforeEditing = nil
        composerMode = .newMessage
    }

    // MARK: Sending

    /// Whether the composer can send now: the conversation is open and takes messages from the person, so not while
    /// it's a request they haven't accepted, unless the ``MessageActionPolicy`` allows answering requests.
    ///
    /// Bind the composer's send controls to it; it doesn't look at the draft. A send while it's false sends nothing,
    /// and in a request leaves a ``failure``.
    public var canSend: Bool {
        guard phase == .ready, let conversation else { return false }
        return actionPolicy.allowsSending(in: conversation)
    }

    /// Sends the draft, with white space and line breaks at its ends trimmed: as a reply when replying, and as the
    /// message's new words when editing.
    ///
    /// The composer empties at once. If the message can't be sent, the draft and the reply come back, unless the
    /// person has started typing something else, and ``failure`` says why. An empty draft sends nothing, and the
    /// unread line goes once the person sends. If the edit is turned down, as when its window closed while the person
    /// typed, the composer keeps the new words and goes on editing, with a ``failure``.
    public func send() async {
        if case .edit(let id, _) = composerMode {
            await saveEdit(of: id)
        } else {
            await send(Message.Body(text: draft.trimmingCharacters(in: .whitespacesAndNewlines)), fromDraft: true)
        }
    }

    /// Sends files the app prepared, such as photos from NamusKitMedia, with a caption: as a reply when replying.
    /// The draft stays as it is.
    ///
    /// - Parameters:
    ///   - attachments: The files, by reference: the app keeps the files themselves.
    ///   - caption: Words to send with them; none by default.
    public func send(_ attachments: [Attachment], caption: String = "") async {
        let body = Message.Body(text: caption.trimmingCharacters(in: .whitespacesAndNewlines), attachments: attachments)
        await send(body, fromDraft: false)
    }

    /// Sends `body`, emptying the draft when it came from it.
    private func send(_ body: Message.Body, fromDraft: Bool) async {
        guard phase == .ready, let conversation else {
            log.warning("Not open: nothing sent")
            return
        }
        guard actionPolicy.allowsSending(in: conversation) else {
            log.warning("Conversation \(redacted: conversationID) is a request: accept it before sending")
            report(.send, ConversationError.requestNotAccepted)
            return
        }
        guard !body.isEmpty else {
            log.warning("Nothing to send: the message is empty")
            return
        }
        let mode = composerMode
        var replyTo: Message.ID?
        if case .reply(let id, _) = mode {
            replyTo = id
            composerMode = .newMessage
        }
        if fromDraft {
            draft = ""
        }
        if unreadDivider != nil {
            unreadDivider = nil
            rebuildTimeline()
        }
        do {
            let sent = try await service.send(body, in: conversationID, inReplyTo: replyTo)
            log.info("""
                Sent \(redacted: sent.id) in \(redacted: conversationID): \(body.attachments.count) attachments, a \
                reply \(replyTo != nil)
                """)
        } catch {
            log.error("Couldn't send a message in \(redacted: conversationID): \(error)")
            if fromDraft, draft.isEmpty {
                draft = body.text
            }
            if let replyTo, composerMode == .newMessage, let original = message(replyTo) {
                composerMode = .reply(replyTo, quote: composerQuote(of: original))
            }
            report(.send, error)
        }
    }

    /// Saves the draft as the new words of the message with `id`.
    private func saveEdit(of id: Message.ID) async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            log.warning("The new words of \(redacted: id) are empty: the edit isn't saved")
            return
        }
        guard let original = allowedMessage(id, for: .edit, operation: .edit) else {
            // Still editing, so the new words stay in the composer; cancelling gives back the draft from before.
            return
        }
        endReplyOrEdit()
        guard text != original.body.text else {
            log.debug("The words of \(redacted: id) didn't change: nothing to save")
            return
        }
        do {
            try await service.edit(id, text: text)
            log.info("Saved the new words of \(redacted: id)")
        } catch {
            log.error("Couldn't save the new words of \(redacted: id): \(error)")
            if composerMode == .newMessage, let current = message(id) {
                draftBeforeEditing = draft
                draft = text
                composerMode = .edit(id, quote: composerQuote(of: current))
            }
            report(.edit, error)
        }
    }

    // MARK: Acting on messages

    /// Reacts to the message with `id` with `emoji`, or takes the person's reaction back for nil.
    ///
    /// Reacting with the emoji the person gave already takes it back, as tapping it again in a picker does.
    public func react(to id: Message.ID, with emoji: String?) async {
        guard let message = allowedMessage(id, for: .react, operation: .react) else { return }
        let yours = message.reactions.first(where: people.isYours)?.emoji
        let chosen = emoji == yours ? nil : emoji
        guard chosen != yours else {
            log.debug("No reaction to \(redacted: id) to take back")
            return
        }
        do {
            try await service.react(to: id, with: chosen)
            log.info("\(public: chosen == nil ? "Took back the reaction to" : "Reacted to") \(redacted: id)")
        } catch {
            log.error("Couldn't react to \(redacted: id): \(error)")
            report(.react, error)
        }
    }

    /// Sends the message with `id` again to those it failed to reach.
    public func retry(_ id: Message.ID) async {
        guard allowedMessage(id, for: .retry, operation: .retry) != nil else { return }
        do {
            try await service.resend(id)
            log.info("Sending \(redacted: id) again")
        } catch {
            log.error("Couldn't send \(redacted: id) again: \(error)")
            report(.retry, error)
        }
    }

    /// Deletes the message with `id`, which the person sent, for everyone: it stays as a placeholder.
    public func delete(_ id: Message.ID) async {
        guard allowedMessage(id, for: .delete, operation: .delete) != nil else { return }
        do {
            try await service.delete(id)
            log.info("Deleted \(redacted: id) for everyone")
        } catch {
            log.error("Couldn't delete \(redacted: id) for everyone: \(error)")
            report(.delete, error)
        }
    }

    /// Removes the message with `id` from this device alone; others keep their copies.
    public func removeMessage(_ id: Message.ID) async {
        guard allowedMessage(id, for: .remove, operation: .removeMessage) != nil else { return }
        do {
            try await service.removeMessage(id)
            log.info("Removed \(redacted: id) from this device")
        } catch {
            log.error("Couldn't remove \(redacted: id) from this device: \(error)")
            report(.removeMessage, error)
        }
    }

    /// The message shown with `id` when the policy allows `action` on it now; otherwise nil, after a warning, and,
    /// for an `operation` the person was told would happen, a ``ConversationError`` failure: `messageNotShown` for a
    /// message no longer shown, and `notAllowed(action)` for one that doesn't allow it, as when its edit window closed
    /// while the menu was open.
    private func allowedMessage(
        _ id: Message.ID,
        for action: MessageAction,
        operation: ConversationFailure.Operation? = nil
    ) -> Message? {
        guard phase == .ready, let conversation else {
            log.warning("Message \(redacted: id): turned down \(public: action.logName), the conversation isn't open")
            return nil
        }
        guard let message = message(id) else {
            log.warning("Message \(redacted: id): turned down \(public: action.logName), it isn't shown")
            if let operation {
                report(operation, ConversationError.messageNotShown)
            }
            return nil
        }
        guard actionPolicy.allows(action, for: message, in: conversation, at: now()) else {
            log.warning("Message \(redacted: id): turned down \(public: action.logName), it doesn't allow it now")
            if let operation {
                report(operation, ConversationError.notAllowed(action))
            }
            return nil
        }
        return message
    }
}

extension MessageAction {
    /// The action's name, for logs.
    var logName: String {
        switch self {
        case .reply: "replying"
        case .react: "reacting"
        case .copy: "copying"
        case .forward: "forwarding"
        case .edit: "editing"
        case .info: "showing its info"
        case .retry: "sending again"
        case .delete: "deleting for everyone"
        case .remove: "removing from this device"
        }
    }
}
