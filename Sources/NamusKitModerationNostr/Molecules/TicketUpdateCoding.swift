import Foundation
import NamusKitModeration
import NamusKitNostr

/// The operator's word on a ticket as a private chat message (NIP-17, kind 14) from one of its keys: its text for the
/// person, and tags that carry the `ReportTicket.Update` a report desk applies.
///
/// Any NIP-17 client shows such a message as an ordinary direct message from the operator; an app that knows the tags
/// reads them too. The app gets the message as it gets any direct message, gift-wrapped, opens it, and hands it here
/// with the key that sealed it; an update it reads goes to the report desk's `receive(_:)`, and a message that isn't
/// one stays a conversation with the operator:
///
/// ```swift
/// let tickets = TicketUpdateCoding(operators: [operatorKey])
/// if let update = tickets.update(from: rumor, author: sealer) {
///     await desk.receive(update)
/// }
/// ```
///
/// The tags, after the message's `p` tag for the person it's to:
///
/// - `["ticket", number]` and `["state", state]`, always, in the words of `ReportTicket.Number` and
///   `ReportTicket.State`;
/// - `["due", seconds]`, when the operator promises to decide by a date, and `["digest", sha256]`, its digest of the
///   report as it recorded it;
/// - for a decision: `["outcome", outcome]`, `["decided", seconds]`, `["automated", "true"]` when no person decided,
///   one `["reason", id, title]` for each reason, with its details as a fourth value when it has some, and for its
///   appeal `["appeal", state]`, `["appeal-until", seconds]` and `["appeal-route", url]`, the body to go to next.
///
/// Dates are whole seconds since 1970, in decimal digits alone, and an update is dated as its message. In what it
/// reads, a decision with no `decided` tag was made when the message was written, an appeal with no `appeal` tag is
/// open, and a decision answers the ticket's report. Tags it doesn't know are skipped, so the operator may add its own.
///
/// Pure value code: it doesn't log. What the tags carry is personal data, and the code that calls it logs no more than
/// that it read an update.
public struct TicketUpdateCoding: Sendable {
    private let operators: Set<PublicKey>

    /// Creates the coding for the operator's keys.
    ///
    /// - Parameter operators: The keys the operator writes updates with, pinned by the app: a message from any other
    ///   key is never an update.
    public init(operators: Set<PublicKey>) {
        self.operators = operators
    }

    /// The update `rumor` carries, or nil when it isn't one of the operator's updates: a message of another kind, from
    /// a key that isn't the operator's or isn't the one that sealed it, or without a ticket or a state; or one whose
    /// tags it knows don't read, so a damaged update is never applied in part.
    ///
    /// - Parameters:
    ///   - rumor: A private chat message, opened from its gift wrap.
    ///   - author: The key that sealed it, which the gift wrap's opening proved.
    public func update(from rumor: UnsignedEvent, author: PublicKey) -> ReportTicket.Update? {
        guard rumor.kind == .directMessage, rumor.author == author, operators.contains(author) else { return nil }
        let reader = TagReader(rumor.tags)
        guard let number = reader.single("ticket", ReportTicket.Number.init(rawValue:)),
              let state = reader.single("state", ReportTicket.State.init(rawValue:)),
              let dueDate = reader.optional("due", Self.date),
              let recordDigest = reader.optional("digest", Self.digest),
              let decision = reader.decision(madeAt: rumor.createdAt, on: number) else {
            return nil
        }
        return ReportTicket.Update(
            number: number, state: state, date: rumor.createdAt, dueDate: dueDate, decision: decision,
            recordDigest: recordDigest
        )
    }

    /// The private chat message that carries `update` from `author` to `recipient`, with `text` for the person, dated
    /// as the update: a rumor to gift-wrap for the recipient, as any NIP-17 message is.
    ///
    /// - Parameters:
    ///   - update: The operator's word on the ticket.
    ///   - author: The operator's key that writes it.
    ///   - recipient: The key of the person who filed the report: theirs, or the one-time key an anonymous report was
    ///     sealed by.
    ///   - text: What the person reads, in their language.
    public func rumor(
        for update: ReportTicket.Update,
        from author: PublicKey,
        to recipient: PublicKey,
        text: String
    ) -> UnsignedEvent {
        var rumor = UnsignedEvent.directMessage(text, from: author, to: [recipient], createdAt: update.date)
        rumor.tags += [Event.Tag("ticket", [update.number.rawValue]), Event.Tag("state", [update.state.rawValue])]
        if let dueDate = update.dueDate {
            rumor.tags.append(Event.Tag("due", [Self.seconds(dueDate)]))
        }
        if let digest = update.recordDigest {
            rumor.tags.append(Event.Tag("digest", [digest]))
        }
        if let decision = update.decision {
            rumor.tags += Self.tags(of: decision)
        }
        return rumor
    }

    /// The tags of `decision`, in order: its outcome, date and who decided, its reasons, then its appeal.
    private static func tags(of decision: ModerationDecision) -> [Event.Tag] {
        var tags = [
            Event.Tag("outcome", [decision.outcome.rawValue]),
            Event.Tag("decided", [seconds(decision.decisionDate)])
        ]
        if decision.isAutomated {
            tags.append(Event.Tag("automated", ["true"]))
        }
        tags += decision.reasons.map { reason in
            Event.Tag("reason", [reason.id, reason.title] + (reason.details.map { [$0] } ?? []))
        }
        if let appeal = decision.appeal {
            tags.append(Event.Tag("appeal", [appeal.state.rawValue]))
            if let deadline = appeal.deadlineDate {
                tags.append(Event.Tag("appeal-until", [seconds(deadline)]))
            }
            if let route = appeal.outsideRoute {
                tags.append(Event.Tag("appeal-route", [route.absoluteString]))
            }
        }
        return tags
    }

    // MARK: Values

    /// `date` in whole seconds since 1970, in decimal digits.
    static func seconds(_ date: Date) -> String {
        String(Int(date.timeIntervalSince1970.rounded(.down)))
    }

    /// The date `text` gives in whole seconds since 1970, in decimal digits alone; nil for anything else.
    static func date(_ text: String) -> Date? {
        guard !text.isEmpty, text.utf8.allSatisfy({ (0x30...0x39).contains($0) }), let seconds = Int(text) else {
            return nil
        }
        return Date(timeIntervalSince1970: TimeInterval(seconds))
    }

    /// `text` when it's a SHA-256 digest as the operator writes it, 64 lowercase hex digits; nil otherwise.
    static func digest(_ text: String) -> String? {
        let isHex = text.utf8.allSatisfy { (0x30...0x39).contains($0) || (0x61...0x66).contains($0) }
        return text.utf8.count == 64 && isHex ? text : nil
    }
}

/// Reads an update's tags by name. Each read gives nil when a tag it knows doesn't read, so the update is refused
/// whole.
private struct TagReader {
    /// Each tag's values, by name, in order.
    private let values: [String: [[String]]]

    init(_ tags: [Event.Tag]) {
        values = Dictionary(grouping: tags, by: \.name).mapValues { $0.map(\.values) }
    }

    /// The first tag named `name`, read by `read` from its first value; nil when there's none or it doesn't read.
    func single<Value>(_ name: String, _ read: (String) -> Value?) -> Value? {
        guard case let value?? = optional(name, read) else { return nil }
        return value
    }

    /// The first tag named `name`, read by `read` from its first value: `.some(nil)` when there's none, and nil when
    /// it doesn't read.
    func optional<Value>(_ name: String, _ read: (String) -> Value?) -> Value?? {
        guard let first = values[name]?.first else { return .some(nil) }
        guard let text = first.first, let value = read(text) else { return nil }
        return .some(value)
    }

    /// The decision the tags hold, made at `date` unless they say when, on the ticket `number`: `.some(nil)` when they
    /// hold none, and nil when they don't read, or name a reason or an appeal with no outcome.
    func decision(madeAt date: Date, on number: ReportTicket.Number) -> ModerationDecision?? {
        guard values["outcome"] != nil else {
            let decisionTags = ["decided", "automated", "reason", "appeal", "appeal-until", "appeal-route"]
            return decisionTags.contains { values[$0] != nil } ? nil : .some(nil)
        }
        guard let outcome = single("outcome", ModerationDecision.Outcome.init(rawValue:)),
              let decided = optional("decided", TicketUpdateCoding.date),
              let automated = optional("automated", { $0 == "true" ? true : nil }),
              let offered = appeal(),
              let given = reasons() else {
            return nil
        }
        return .some(ModerationDecision(
            outcome: outcome,
            reasons: given,
            decisionDate: decided ?? date,
            isAutomated: automated ?? false,
            appeal: offered,
            caseNumber: number
        ))
    }

    /// Every `reason` tag, in order, as an identifier, a title and any details; nil when one has fewer than two values.
    private func reasons() -> [ModerationDecision.Reason]? {
        var reasons: [ModerationDecision.Reason] = []
        for fields in values["reason"] ?? [] {
            guard fields.count >= 2 else { return nil }
            let details = fields.dropFirst(2).first
            reasons.append(ModerationDecision.Reason(id: fields[0], title: fields[1], details: details))
        }
        return reasons
    }

    /// The appeal the tags hold, open unless an `appeal` tag says otherwise: `.some(nil)` when they hold none, and nil
    /// when a tag doesn't read.
    private func appeal() -> ModerationDecision.Appeal?? {
        guard let state = optional("appeal", ModerationDecision.Appeal.State.init(rawValue:)),
              let deadline = optional("appeal-until", TicketUpdateCoding.date),
              let route = optional("appeal-route", Self.route) else {
            return nil
        }
        guard state != nil || deadline != nil || route != nil else { return .some(nil) }
        return .some(ModerationDecision.Appeal(deadlineDate: deadline, state: state ?? .open, outsideRoute: route))
    }

    /// The link `text` gives, with a scheme and a host; nil for anything else.
    private static func route(_ text: String) -> URL? {
        guard let url = URL(string: text), url.scheme != nil, url.host() != nil else { return nil }
        return url
    }
}
