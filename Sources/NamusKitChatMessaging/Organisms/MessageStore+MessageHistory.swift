import NamusKitMessaging

/// The store is the history an indexer reads: its own methods meet the requirements, and log what they read.
extension MessageStore: MessageHistory {}
