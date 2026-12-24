import Foundation
import NamusKitCore
import NamusKitUI

extension ConversationModel {
    // MARK: Offers

    /// Makes an offer of `amount`: sends its first step, under a new identifier, with the sentence for it as its words,
    /// "Offered ₹4,500", in the model's locale.
    ///
    /// It goes as a reply when replying, and the draft stays as it is. A step that breaks a rule of steps, such as an
    /// amount that isn't above zero, isn't sent, and leaves a ``failure`` with ``ConversationError/invalidOffer``; one
    /// in a request the person hasn't accepted leaves ``ConversationError/requestNotAccepted``, as any message does.
    ///
    /// The failure comes back too, so a sheet that sends the amount can stay open and say so:
    ///
    /// ```swift
    /// if let failure = await model.makeOffer(amount: amount, currencyCode: "INR") { throw failure.error }
    /// ```
    ///
    /// - Parameters:
    ///   - amount: The amount offered, above zero, in the currency's main unit.
    ///   - currencyCode: Its currency, as an ISO 4217 code of three capital letters, such as "INR".
    ///   - subject: What the offer is about, when it isn't the conversation's own subject; nil, the default, for the
    ///     conversation's own.
    ///   - expirationDate: When the offer lapses unanswered; nil, the default, for never.
    /// - Returns: Nil once the service kept the step; otherwise the ``failure`` it left.
    @discardableResult
    public func makeOffer(
        amount: Decimal,
        currencyCode: String,
        subject: ConversationRecord.Subject? = nil,
        expirationDate: Date? = nil
    ) async -> ConversationFailure? {
        guard let step = MessageRecord.Offer(
            id: MessageRecord.Offer.ID(),
            step: .make,
            amount: amount,
            currencyCode: currencyCode,
            subject: subject,
            expirationDate: expirationDate
        ), let body = body(for: step) else {
            return refuseInvalidOffer(.make)
        }
        return await send(body, fromDraft: false)?.failure
    }

    /// Answers the offer with `id`: accepts its latest amount, counters it with `amount`, declines it, or withdraws the
    /// person's own, sending the step with the sentence for it as its words, in the model's locale.
    ///
    /// It sends only a step the offer allows the person now, by turn and by the app's offer policy, as the offer's
    /// card shows them, measured on the injected clock, so an offer that lapsed while the card showed is answered no
    /// more. From the moment an answer goes until the service's change shows it, or it fails, the offer takes no
    /// other: its card offers no answers, so a second tap sends no second step. An answer goes as no reply, and a
    /// reply the person started stays in the composer. Otherwise nothing is sent, and a ``failure`` says why:
    /// ``ConversationError/offerNotAllowed(_:)`` with the step, ``ConversationError/messageNotShown`` for an offer
    /// whose make the timeline doesn't show, as when it's on a page not yet read, ``ConversationError/invalidOffer``
    /// for a counter with no amount above zero, or an expiry on another step, and ``ConversationError/notOpen``
    /// while the conversation isn't open.
    ///
    /// The failure comes back too, so the counter's sheet can stay open and say so:
    ///
    /// ```swift
    /// if let failure = await model.respond(to: id, with: .counter, amount: amount) { throw failure.error }
    /// ```
    ///
    /// - Parameters:
    ///   - id: The offer's identifier, as its card's ``NamusKitUI/OfferSummary/id`` names it.
    ///   - response: The step: accept, counter, decline or withdraw.
    ///   - amount: For a counter, the amount it names; ignored by the other steps. An accept names the latest amount.
    ///   - expirationDate: For a counter, when it lapses unanswered; nil, the default, for never.
    /// - Returns: Nil once the service kept the step; otherwise the ``failure`` it left.
    @discardableResult
    public func respond(
        to id: MessageRecord.Offer.ID,
        with response: OfferSummary.Step,
        amount: Decimal? = nil,
        expirationDate: Date? = nil
    ) async -> ConversationFailure? {
        guard phase == .ready else {
            log.warning("Not open: nothing sent for \(public: response.logName) an offer")
            return report(.send, ConversationError.notOpen)
        }
        guard let offer = foldShownOffers().negotiation(id) else {
            log.warning("Offer \(redacted: id): turned down \(public: response.logName) it, it isn't shown")
            return report(.send, ConversationError.messageNotShown)
        }
        guard offer.responses(for: people.you, narrowedBy: offerAnswers).contains(response) else {
            log.warning("""
                Offer \(redacted: id): turned down \(public: response.logName) it, the offer doesn't allow it now
                """)
            return report(.send, ConversationError.offerNotAllowed(response))
        }
        let named: Decimal? = switch response {
        case .counter: amount
        case .accept: offer.amount
        case .make, .decline, .withdraw: nil
        }
        guard let step = MessageRecord.Offer(
            id: id,
            step: response,
            amount: named,
            currencyCode: offer.currencyCode,
            subject: offer.subject,
            expirationDate: expirationDate
        ), let body = body(for: step) else {
            return refuseInvalidOffer(response)
        }
        return await sendAnswer(body, to: id)
    }

    /// Sends the answer `body` to the offer with `id`, as no reply, holding the offer until the answer shows or fails.
    private func sendAnswer(_ body: MessageRecord.Body, to id: MessageRecord.Offer.ID) async -> ConversationFailure? {
        let session = session
        offerAnswersInFlight[id] = .sending
        rebuildTimeline()
        let outcome = await send(body, fromDraft: false, asReply: false)
        guard self.session == session else { return outcome?.failure }
        if case .sent(let sent) = outcome {
            offerAnswersInFlight[id] = .kept(sent.key)
        } else {
            offerAnswersInFlight[id] = nil
        }
        rebuildTimeline()
        return outcome?.failure
    }

    /// The message body for `step`: its sentence, in the model's locale, as its words; nil when it has none.
    private func body(for step: MessageRecord.Offer) -> MessageRecord.Body? {
        let price = step.amount.map { Price(amount: $0, currencyCode: step.currencyCode) }
        guard let text = OfferSummary.fallbackText(for: step.step, price: price, locale: locale) else { return nil }
        return MessageRecord.Body(text: text, offer: step)
    }

    /// Turns down a step that breaks a rule of steps, with a failure that says so, and gives it back.
    private func refuseInvalidOffer(_ step: OfferSummary.Step) -> ConversationFailure {
        log.warning("Turned down \(public: step.logName) an offer: the step breaks a rule of steps, nothing sent")
        return report(.send, ConversationError.invalidOffer)
    }

    // MARK: Answers on their way

    /// The answers the person may give on an offer now: those the app's offer policy allows, and none while an answer
    /// of theirs to it is on its way. The cards and ``respond(to:with:amount:expirationDate:)`` both ask it.
    var offerAnswers: @Sendable (OfferProgress.Negotiation, PersonID) -> [OfferSummary.Step] {
        let held = Set(offerAnswersInFlight.keys)
        let policy = offerPolicy
        return { offer, person in held.contains(offer.id) ? [] : policy(offer, person) }
    }

    /// Lets go of the offers whose answer the messages shown now hold.
    func releaseShownOfferAnswers() {
        let shown = Set(messages.map(\.key))
        offerAnswersInFlight = offerAnswersInFlight.filter { _, answer in
            guard case .kept(let key) = answer else { return true }
            return !shown.contains(key)
        }
    }

    // MARK: Where the offers shown stand

    /// Where the offers among the messages shown stand now, folded as the conversation's kind reads a failed step.
    func foldShownOffers() -> OfferProgress {
        guard let conversation else { return OfferProgress() }
        return OfferProgress(messages, in: conversation.kind, at: now())
    }

    /// Keeps `progress`, the offers' standing the timeline was just laid out with: logs each step it newly ignored,
    /// by its kind and why alone, and waits on the stopwatch for the next open offer to lapse.
    func takeOfferProgress(_ progress: OfferProgress) {
        let known = Set(offerProgress.ignored.map(\.message))
        for step in progress.ignored where !known.contains(step.message) {
            log.warning("A step \(public: step.step.logName) an offer \(public: step.reason.logName): it's ignored")
        }
        offerProgress = progress
        scheduleOfferExpiry(at: progress.nextExpirationDate)
    }

    /// Lays the timeline out again once `date` comes, by the stopwatch, so the offer that lapses then shows it.
    private func scheduleOfferExpiry(at date: Date?) {
        guard let date else {
            tasks.cancel(.offerExpiry)
            return
        }
        let deadline = stopwatch.elapsed + .seconds(max(0, date.timeIntervalSince(now())))
        let stopwatch = stopwatch
        tasks.run(.offerExpiry, Task { [weak self] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            self?.offerLapsed()
        })
    }

    /// Shows the offer that lapsed.
    private func offerLapsed() {
        log.debug("An open offer lapsed: the timeline shows it")
        rebuildTimeline()
    }
}

/// Where the person's answer to an offer is on its way.
enum OfferAnswerInFlight: Hashable, Sendable {
    /// The service is sending it.
    case sending
    /// The service kept it, as the message with this key, which no change has shown yet.
    case kept(MessageRecord.Key)
}

extension OfferSummary.Step {
    /// The step's name, for logs.
    var logName: String {
        switch self {
        case .make: "making"
        case .counter: "countering"
        case .accept: "accepting"
        case .decline: "declining"
        case .withdraw: "withdrawing"
        }
    }
}

extension OfferProgress.IgnoredStep.Reason {
    /// Why a step was ignored, for logs.
    var logName: String {
        switch self {
        case .outOfTurn: "came out of turn"
        case .afterEnd: "came after the offer ended"
        case .unknownOffer: "answers an offer that isn't shown"
        case .mismatched: "names another currency or amount"
        }
    }
}
