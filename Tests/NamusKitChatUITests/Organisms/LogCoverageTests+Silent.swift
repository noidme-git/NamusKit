import NamusKitChatUI
import Testing

// MARK: - What doesn't log

extension LogCoverageTests {
    @Test("Every public type, and every other kit's type this one extends, logs or is listed as silent with its reason")
    func everyTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitChatUI")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        let othersExtended = try PublicTypes.extended(inKit: "NamusKitChatUI").filter { name in
            !declared.contains(String(name.split(separator: ".")[0]))
        }
        #expect(othersExtended == Set(LogCoverage.silentExtensions.keys))
        for (type, reason) in LogCoverage.silentTypes.merging(LogCoverage.silentExtensions, uniquingKeysWith: +) {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /chat-ui(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

// MARK: - Queries that don't log

extension LogCoverageTests {
    @Test("The model's queries, which screens ask while they draw, write nothing")
    func queriesAreSilent() async {
        let service = ScriptedConversationService(messages: [zebraIncoming("theirs", at: 950)])
        let model = loggedModel(service)
        await model.start()
        let written = sink.entries.count
        _ = model.actions(for: zid("theirs"))
        _ = model.actions(for: zid("nowhere"))
        _ = model.message(zid("theirs"))
        _ = model.canSend
        #expect(sink.entries.count == written)
        #expect(Set(LogCoverage.silentMembers.keys) == ["actions(for:)", "message(_:)", "canSend"])
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "ConversationModel": "chat-ui.conversation"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "MessengerConversationService": """
            Passes each call straight to NamusKitMessaging's Messenger and MessageStore, which log it under \
            "messaging" and "messaging.store"; the model logs the action and its outcome.
            """,
        "ConversationService": "A seam: its implementations log what they do; the model logs every call's outcome.",
        "PeopleDirectory": "A seam the app implements over its own data: a snapshot read for each message shown.",
        "MediaDirectory": "A seam the app implements over its own data: a snapshot read for each attachment shown.",
        "ConversationRecord": """
            A value the service hands over: the model logs a conversation only by its identifier, redacted.
            """,
        "MessageRecord": """
            A value whose words and files are personal: the model logs a message only by its key, redacted.
            """,
        "AuthorSummary": "A value whose name is personal: the model logs a person only by their identifier, redacted.",
        "AttachmentItem": """
            A value whose reference and file name are personal: the model logs how many a message carries.
            """,
        "MessageItem": "A value whose words are personal: the model logs a message only by its identifier, redacted.",
        "TimelineItem": "A value: the model logs how many messages it shows.",
        "ComposerMode": "A value: the model logs a reply or an edit as it starts, ends or is saved.",
        "ComposingAuthor": "A value: the model logs who starts and stops composing, redacted.",
        "ConversationFailure": "A value: the model logs each failure, by the error's case, as it keeps it.",
        "ConversationError": "An error: the model logs each refusal as a warning, naming the action, as it reports it.",
        "MessageAction": "A value: the model logs an action it carries out, or turns down.",
        "RunPolicy": "Pure value code that decides runs while the timeline is laid out; nothing to recover from.",
        "MessageActionPolicy": "Pure value code: the model logs what it allows, and every action it turns down."
    ]

    /// The members of types that log which write nothing, and why.
    static let silentMembers: [String: String] = [
        "actions(for:)": """
            ConversationModel's query for a message's menu, which screens ask while they draw: the model logs an \
            action when it's taken or turned down.
            """,
        "message(_:)": "ConversationModel's lookup of a message shown, a query with nothing to decide.",
        "canSend": "ConversationModel's query for the send controls: the model logs a send it turns down."
    ]

    /// The types of other kits this kit extends, and why their extensions don't log.
    static let silentExtensions: [String: String] = [
        "DeliveryStatus": "A pure adapter from a message's delivery state to its marks.",
        "ContentKind": "A pure adapter from an attachment's content type or media description to its kind.",
        "ReactionSummary": "A pure adapter that tallies a message's reactions.",
        "QuoteSummary": "A pure adapter from a message to its quote.",
        "Presence.Composing": "The name of what's being composed, for the model's logs."
    ]
}
