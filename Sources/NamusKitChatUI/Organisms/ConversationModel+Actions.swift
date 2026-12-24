import Foundation
import NamusKitCore

extension ConversationModel {
    // MARK: What a message allows

    /// The actions the message with `key` allows now, in the order its menu lists them; none for a message the
    /// timeline doesn't show.
    ///
    /// A query a screen asks as it builds a menu, so it writes nothing to the log; an action that's taken, or turned
    /// down, is logged then.
    public func actions(for key: MessageRecord.Key) -> [MessageAction] {
        guard let message = message(key), let conversation else { return [] }
        return actionPolicy.actions(for: message, in: conversation, at: now())
    }

    // MARK: Composing

    /// Starts a reply to the message with `key`: the composer quotes it, and ``send()`` sends the draft as its reply.
    ///
    /// An edit under way ends first, giving back the draft from before it.
    public func startReply(to key: MessageRecord.Key) {
        guard let message = allowedMessage(key, for: .reply) else { return }
        if case .edit = composerMode {
            endReplyOrEdit()
        }
        composerMode = .reply(key, quote: composerQuote(of: message))
        log.info("Replying to \(redacted: key)")
    }

    /// Starts editing the message with `key`, which the person sent: the draft becomes its words, the composer
    /// quotes it, and ``send()`` saves the new words.
    ///
    /// The draft from before is kept, and given back when the edit ends.
    public func startEditing(_ key: MessageRecord.Key) {
        guard let message = allowedMessage(key, for: .edit) else { return }
        if case .edit = composerMode {
            // Moving from one edit to another keeps the draft from before the first.
        } else {
            draftBeforeEditing = draft
        }
        draft = message.body.text
        composerMode = .edit(key, quote: composerQuote(of: message))
        log.info("Editing \(redacted: key)")
    }

    /// Ends a reply or an edit without sending: an edit gives back the draft from before it.
    public func cancelReplyOrEdit() {
        switch composerMode {
        case .newMessage:
            log.debug("Neither replying nor editing: nothing to cancel")
        case .reply(let key, _):
            endReplyOrEdit()
            log.info("Cancelled the reply to \(redacted: key)")
        case .edit(let key, _):
            endReplyOrEdit()
            log.info("Cancelled editing \(redacted: key)")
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
    /// person has started typing something else, and ``failure`` says why: ``ConversationError/notOpen`` while the
    /// conversation isn't open. An empty draft sends nothing, and the
    /// unread line goes once the person sends. If the edit is turned down, as when its window closed while the person
    /// typed, the composer keeps the new words and goes on editing, with a ``failure``.
    public func send() async {
        if case .edit(let key, _) = composerMode {
            await saveEdit(of: key)
        } else {
            let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            await send(MessageRecord.Body(text: text), fromDraft: true)
        }
    }

    /// Sends files the app prepared, such as photos from NamusKitMedia, with a caption: as a reply when replying.
    /// The draft stays as it is.
    ///
    /// - Parameters:
    ///   - attachments: The files, by reference: the app keeps the files themselves.
    ///   - caption: Words to send with them; none by default.
    public func send(_ attachments: [MessageRecord.Attachment], caption: String = "") async {
        let text = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = MessageRecord.Body(text: text, attachments: attachments)
        await send(body, fromDraft: false)
    }

    /// Sends a part the app defines, such as a shared item, with `text` as its fallback: what an app that doesn't know
    /// the part's kind or version shows. It goes as a reply when replying, and the draft stays as it is.
    ///
    /// A part needs fallback words: with `text` blank, nothing is sent. Its message offers no edit, since the composer
    /// edits words alone.
    ///
    /// - Parameters:
    ///   - part: The part.
    ///   - text: Its fallback words, with white space and line breaks at their ends trimmed.
    public func send(_ part: MessageRecord.Part, text: String) async {
        let fallback = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fallback.isEmpty else {
            log.warning("A part needs fallback words: nothing sent")
            return
        }
        await send(MessageRecord.Body(text: fallback, part: part), fromDraft: false)
    }

    /// Sends `body`, emptying the draft when it came from it, and as a reply when replying, unless `asReply` is
    /// false, which leaves the reply in the composer.
    ///
    /// - Returns: The message as the service kept it, or the failure the model now keeps; nil when there was nothing
    ///   to send.
    @discardableResult
    func send(
        _ body: MessageRecord.Body,
        fromDraft: Bool,
        asReply: Bool = true
    ) async -> SendOutcome? {
        guard phase == .ready, let conversation else {
            log.warning("Not open: nothing sent")
            return .failed(report(.send, ConversationError.notOpen))
        }
        guard actionPolicy.allowsSending(in: conversation) else {
            log.warning("Conversation \(redacted: conversationID) is a request: accept it before sending")
            return .failed(report(.send, ConversationError.requestNotAccepted))
        }
        guard !body.isEmpty else {
            log.warning("Nothing to send: the message is empty")
            return nil
        }
        var replyTo: MessageRecord.Key?
        if asReply, case .reply(let key, _) = composerMode {
            replyTo = key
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
            let sent = try await service.send(body, in: conversationID, inReplyTo: replyTo?.id)
            log.info("""
                Sent \(redacted: sent.key) in \(redacted: conversationID): \(body.attachments.count) attachments, a \
                part \(body.part != nil), an offer step \(public: body.offer?.step.logName ?? "none"), a reply \
                \(replyTo != nil)
                """)
            return .sent(sent)
        } catch {
            log.error("Couldn't send a message in \(redacted: conversationID): \(error)")
            if fromDraft, draft.isEmpty {
                draft = body.text
            }
            if let replyTo, composerMode == .newMessage, let original = message(replyTo) {
                composerMode = .reply(replyTo, quote: composerQuote(of: original))
            }
            return .failed(report(.send, error))
        }
    }

    /// Saves the draft as the new words of the message with `key`.
    private func saveEdit(of key: MessageRecord.Key) async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            log.warning("The new words of \(redacted: key) are empty: the edit isn't saved")
            return
        }
        guard let original = allowedMessage(key, for: .edit, operation: .edit) else {
            // Still editing, so the new words stay in the composer; cancelling gives back the draft from before.
            return
        }
        endReplyOrEdit()
        guard text != original.body.text else {
            log.debug("The words of \(redacted: key) didn't change: nothing to save")
            return
        }
        do {
            try await service.edit(key, text: text)
            log.info("Saved the new words of \(redacted: key)")
        } catch {
            log.error("Couldn't save the new words of \(redacted: key): \(error)")
            if composerMode == .newMessage, let current = message(key) {
                draftBeforeEditing = draft
                draft = text
                composerMode = .edit(key, quote: composerQuote(of: current))
            }
            report(.edit, error)
        }
    }

    // MARK: Acting on messages

    /// Reacts to the message with `key` with `emoji`, or takes the person's reaction back for nil.
    ///
    /// Reacting with the emoji the person gave already takes it back, as tapping it again in a picker does.
    public func react(to key: MessageRecord.Key, with emoji: String?) async {
        guard let message = allowedMessage(key, for: .react, operation: .react) else { return }
        let yours = message.reactions.first { $0.author == people.you }?.emoji
        let chosen = emoji == yours ? nil : emoji
        guard chosen != yours else {
            log.debug("No reaction to \(redacted: key) to take back")
            return
        }
        do {
            try await service.react(to: key, with: chosen)
            log.info("\(public: chosen == nil ? "Took back the reaction to" : "Reacted to") \(redacted: key)")
        } catch {
            log.error("Couldn't react to \(redacted: key): \(error)")
            report(.react, error)
        }
    }

    /// Sends the message with `key` again to those it failed to reach.
    ///
    /// Offered where ``actions(for:)`` holds `.resend`, which a failed offer step in a direct conversation never does:
    /// give the bubble its Try Again only then, not on a failed status alone.
    public func resend(_ key: MessageRecord.Key) async {
        guard allowedMessage(key, for: .resend, operation: .resend) != nil else { return }
        do {
            try await service.resend(key)
            log.info("Sending \(redacted: key) again")
        } catch {
            log.error("Couldn't send \(redacted: key) again: \(error)")
            report(.resend, error)
        }
    }

    /// Deletes the message with `key`, which the person sent, for everyone: it stays as a placeholder.
    public func delete(_ key: MessageRecord.Key) async {
        guard allowedMessage(key, for: .delete, operation: .delete) != nil else { return }
        do {
            try await service.delete(key)
            log.info("Deleted \(redacted: key) for everyone")
        } catch {
            log.error("Couldn't delete \(redacted: key) for everyone: \(error)")
            report(.delete, error)
        }
    }

    /// Removes the message with `key` from this device alone; others keep their copies.
    public func remove(_ key: MessageRecord.Key) async {
        guard allowedMessage(key, for: .remove, operation: .remove) != nil else { return }
        do {
            try await service.removeMessage(key)
            log.info("Removed \(redacted: key) from this device")
        } catch {
            log.error("Couldn't remove \(redacted: key) from this device: \(error)")
            report(.remove, error)
        }
    }

    /// The message shown with `key` when the policy allows `action` on it now; otherwise nil, after a warning, and,
    /// for an `operation` the person was told would happen, a ``ConversationError`` failure: `messageNotShown` for a
    /// message no longer shown, and `notAllowed(action)` for one that doesn't allow it, as when its edit window closed
    /// while the menu was open.
    private func allowedMessage(
        _ key: MessageRecord.Key,
        for action: MessageAction,
        operation: ConversationFailure.Operation? = nil
    ) -> MessageRecord? {
        guard phase == .ready, let conversation else {
            log.warning("Message \(redacted: key): turned down \(public: action.logName), the conversation isn't open")
            return nil
        }
        guard let message = message(key) else {
            log.warning("Message \(redacted: key): turned down \(public: action.logName), it isn't shown")
            if let operation {
                report(operation, ConversationError.messageNotShown)
            }
            return nil
        }
        guard actionPolicy.allows(action, for: message, in: conversation, at: now()) else {
            log.warning("Message \(redacted: key): turned down \(public: action.logName), it doesn't allow it now")
            if let operation {
                report(operation, ConversationError.notAllowed(action))
            }
            return nil
        }
        return message
    }
}

/// What a send came to.
enum SendOutcome {
    /// The service kept the message, as it's given here.
    case sent(MessageRecord)
    /// It wasn't sent, and the model keeps this failure.
    case failed(ConversationFailure)

    /// The failure, or nil for a message the service kept.
    var failure: ConversationFailure? {
        if case .failed(let failure) = self { failure } else { nil }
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
        case .resend: "sending again"
        case .delete: "deleting for everyone"
        case .remove: "removing from this device"
        }
    }
}
