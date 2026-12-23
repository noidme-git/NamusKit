extension MessageRecord {
    /// Whether the message comes before `other` in its conversation's history: by history date, then by identifier and
    /// author, so messages of one moment always come in one order.
    ///
    /// It decides which of two authors' messages with one identifier a reply quotes: the first, which a later message
    /// reusing its identifier can't take the place of.
    func comesBefore(_ other: MessageRecord) -> Bool {
        (historyDate, key.id.rawValue, key.author.rawValue)
            < (other.historyDate, other.key.id.rawValue, other.key.author.rawValue)
    }
}
