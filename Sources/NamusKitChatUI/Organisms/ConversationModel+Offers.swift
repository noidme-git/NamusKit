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
    /// - Parameters:
    ///   - amount: The amount offered, above zero, in the currency's main unit.
    ///   - currencyCode: Its currency, as an ISO 4217 code of three capital letters, such as "INR".
    ///   - subject: What the offer is about, when it isn't the conversation's own subject; nil, the default, for the
    ///     conversation's own.
    ///   - expirationDate: When the offer lapses unanswered; nil, the default, for never.
    public func makeOffer(
        amount: Decimal,
        currencyCode: String,
        subject: ConversationRecord.Subject? = nil,
        expirationDate: Date? = nil
    ) async {
        guard let step = MessageRecord.Offer(
            id: MessageRecord.Offer.ID(),
            step: .make,
            amount: amount,
            currencyCode: currencyCode,
            subject: subject,
            expirationDate: expirationDate
        ) else {
            refuseInvalidOffer(.make)
            return
        }
        await send(step)
    }

    /// Answers the offer with `id`: accepts its latest amount, counters it with `amount`, declines it, or withdraws the
    /// person's own, sending the step with the sentence for it as its words, in the model's locale.
    ///
    /// It sends only a step the offer allows the person now, by turn and by the app's offer policy, as the offer's
    /// card shows them, measured on the injected clock, so an offer that lapsed while the card showed is answered no
    /// more. Otherwise nothing is sent, and a ``failure`` says why: ``ConversationError/offerNotAllowed(_:)`` with the
    /// step, ``ConversationError/messageNotShown`` for an offer whose make the timeline doesn't show, and
    /// ``ConversationError/invalidOffer`` for a counter with no amount above zero.
    ///
    /// - Parameters:
    ///   - id: The offer's identifier, as its card's ``NamusKitUI/OfferSummary/id`` names it.
    ///   - response: The step: accept, counter, decline or withdraw.
    ///   - amount: For a counter, the amount it names; ignored by the other steps. An accept names the latest amount.
    public func respond(
        to id: MessageRecord.Offer.ID,
        with response: OfferSummary.Step,
        amount: Decimal? = nil
    ) async {
        guard phase == .ready else {
            log.warning("Not open: nothing sent for \(public: response.logName) an offer")
            return
        }
        guard let offer = OfferProgress(messages, at: now()).negotiation(id) else {
            log.warning("Offer \(redacted: id): turned down \(public: response.logName) it, it isn't shown")
            report(.send, ConversationError.messageNotShown)
            return
        }
        guard offer.responses(for: people.you, narrowedBy: offerPolicy).contains(response) else {
            log.warning("""
                Offer \(redacted: id): turned down \(public: response.logName) it, the offer doesn't allow it now
                """)
            report(.send, ConversationError.offerNotAllowed(response))
            return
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
            subject: offer.subject
        ) else {
            refuseInvalidOffer(response)
            return
        }
        await send(step)
    }

    /// Sends `step` with its sentence, in the model's locale, as its words.
    private func send(_ step: MessageRecord.Offer) async {
        let price = step.amount.map { Price(amount: $0, currencyCode: step.currencyCode) }
        guard let text = OfferSummary.fallbackText(for: step.step, price: price, locale: locale) else {
            refuseInvalidOffer(step.step)
            return
        }
        await send(MessageRecord.Body(text: text, offer: step), fromDraft: false)
    }

    /// Turns down a step that breaks a rule of steps, with a failure that says so.
    private func refuseInvalidOffer(_ step: OfferSummary.Step) {
        log.warning("Turned down \(public: step.logName) an offer: the step breaks a rule of steps, nothing sent")
        report(.send, ConversationError.invalidOffer)
    }

    // MARK: Where the offers shown stand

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
