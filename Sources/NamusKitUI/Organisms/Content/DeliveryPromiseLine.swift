import NamusKitCore
import SwiftUI

/// When an order would arrive and what delivery costs, in a line or two: the app's lead words, the arrival, the fee,
/// the time left to order by the cut-off, and another option, such as faster delivery, on a line of its own.
///
/// ```swift
/// DeliveryPromiseLine(
///     product.delivery,                       // "Standard delivery Wednesday", ordered in the next 3 hr, 20 min
///     alternative: product.expressDelivery,   // "Express delivery Tomorrow ₹60"
///     cutoffTitle: Text("Order in the next")
/// )
/// DeliveryPromiseLine(product.delivery, style: .compact)   // on a card: no cut-off, so a grid stays still
/// ```
///
/// Each option shows the ``DeliveryEstimate`` the app gives as it is: its ``DeliveryEstimate/title``, the app's lead
/// words, such as "Standard delivery"; its arrival, written as ``ArrivalText`` writes one and in the emphasis role; and
/// its fee, as ``PriceText`` shows one, "Free" for nothing. In the full style, an option whose cut-off is still to come
/// shows the app's `cutoffTitle` with the time left under it, in hours and minutes, each minute, as a countdown in
/// ``CountdownText/Style/minutes`` counts, and in the warning's colour in the last hour; once the cut-off passes, that
/// line goes, and the app updates the estimate. Without the app's words for the cut-off, the time left would say
/// nothing, so it doesn't show. An option that can't be delivered shows the app's words for it and its notes in the
/// warning's colour, after a warning symbol, so it shows by more than its colour. An option it can deliver leaves its
/// notes out, as they aren't part of the promise: show them beside the line, or use ``DeliveryCheck``, which shows them
/// either way. The kit works out none of it, so a line never claims a day, a fee or a deadline the app didn't give. On
/// an order's row, the app's words take a tone of its choosing with `textTone(_:)`, such as success for "Arriving
/// tomorrow". The parts wrap onto more lines where the width runs out, and every line starts at the leading edge, so it
/// mirrors right to left.
///
/// VoiceOver reads the line as one element, its words in the order drawn: "Standard delivery, Wednesday, 2 December,
/// Order in the next, 3 hours, 20 minutes, Express delivery, Tomorrow, 60 Indian rupees". The time left reads as it is
/// when the line is focused, and never aloud as it changes. The line draws again each minute before a cut-off, and only
/// as each day starts where it shows none.
///
/// It writes to the log under "ui.delivery-promise-line", at debug: how many options it shows and whether a cut-off
/// shows with them, as it appears and as either changes. Never a date, a fee, a place or the app's words. Its countdown
/// writes its own phases.
///
/// Don't use it to ask for a place where none is set: that's ``LocationLine``, which a person taps to choose one.
/// Don't use it for a postal code's check, its facts and payment on delivery: that's ``DeliveryCheck``. To open the
/// app's delivery details from it, put it in a button.
///
/// - Made of: the app's words in text looks, the arrival in ``ArrivalFormatStyle``, a ``PriceText``, a countdown's face
///   in minutes as ``CountdownText`` draws it, and an ``Icon`` where it can't deliver, in a ``FlowStack`` for each
///   line.
/// - Used by: ``CartRow``'s delivery, ``ListingRow``, ``ProductCard``, and an app's product pages, cards, carts and
///   order rows.
public struct DeliveryPromiseLine: View {
    /// How much of a promise a line shows.
    public enum Style: Sendable, Hashable, CaseIterable {
        /// Each option's words, arrival and fee, and under each, the time left to order by its cut-off: for a
        /// product's page, where people decide to buy.
        case full
        /// Each option's words, arrival and fee, without the cut-off, so a grid of cards or a list of rows stays
        /// still.
        case compact
    }

    private let estimate: DeliveryEstimate
    private let alternative: DeliveryEstimate?
    private let style: Style
    private let cutoffTitle: Text?

    /// Creates a delivery promise.
    ///
    /// - Parameters:
    ///   - estimate: The delivery the app promises first, such as its standard one.
    ///   - alternative: Another option, on a line of its own, such as faster delivery for a fee; none by default.
    ///   - style: How much of the promise shows: everything, the default, or all but the cut-off.
    ///   - cutoffTitle: The app's words before the time left to order by the cut-off, such as "Order in the next".
    ///     Nil, the default, shows no cut-off.
    public init(
        _ estimate: DeliveryEstimate,
        alternative: DeliveryEstimate? = nil,
        style: Style = .full,
        cutoffTitle: Text? = nil
    ) {
        self.estimate = estimate
        self.alternative = alternative
        self.style = style
        self.cutoffTitle = cutoffTitle
    }

    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone

    /// The line.
    public var body: some View {
        let options = [estimate] + [alternative].compactMap(\.self)
        let cutoffs = DeliveryPromiseLineLook.cutoffs(of: options, style: style, hasTitle: cutoffTitle != nil)
        TimelineView(DeliveryPromiseSchedule(cutoffs: cutoffs, calendar: calendar, timeZone: timeZone)) { context in
            DeliveryPromiseFace(
                estimate: estimate,
                alternative: alternative,
                style: style,
                cutoffTitle: cutoffTitle,
                now: context.date
            )
        }
    }
}

/// A delivery promise at one moment: its options, what VoiceOver reads, and what it writes as what it shows changes.
/// ``DeliveryPromiseLine`` draws it at each moment its schedule gives; the tests draw it at a fixed one.
struct DeliveryPromiseFace: View {
    let estimate: DeliveryEstimate
    let alternative: DeliveryEstimate?
    let style: DeliveryPromiseLine.Style
    let cutoffTitle: Text?
    let now: Date

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.locale) private var locale
    @EnvironmentLog private var log

    var body: some View {
        let options = [estimate] + [alternative].compactMap(\.self)
        let shown = DeliveryPromiseLineLook.Shown(options, style: style, hasTitle: cutoffTitle != nil, now: now)
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            option(estimate)
            if let alternative {
                option(alternative)
            }
        }
        .textMarkRoom(.vertical)
        .viewAccessibility(DeliveryPromiseLineLook.accessibility(
            options,
            style: style,
            cutoffTitle: cutoffTitle,
            at: DeliveryPromiseLineLook.Moment(now: now, calendar: calendar, timeZone: timeZone, locale: locale)
        ))
        .onAppear {
            DeliveryPromiseLineEvents(log: log).shown(shown)
        }
        .onChange(of: shown) { _, shown in
            DeliveryPromiseLineEvents(log: log).shown(shown)
        }
    }

    /// `option`, with its cut-off where the line shows one at this moment.
    private func option(_ option: DeliveryEstimate) -> DeliveryPromiseOption {
        DeliveryPromiseOption(
            estimate: option,
            cutoff: DeliveryPromiseLineLook.cutoff(of: option, style: style, hasTitle: cutoffTitle != nil, now: now),
            cutoffTitle: cutoffTitle,
            now: now
        )
    }
}

/// One option of a delivery promise: its words, arrival and fee as one line that wraps, and its cut-off's line under
/// them; or, where it can't be delivered, the app's words and notes in the warning's colour after a warning symbol.
private struct DeliveryPromiseOption: View {
    let estimate: DeliveryEstimate
    /// The cut-off the option shows the time left to; nil for none.
    let cutoff: Date?
    let cutoffTitle: Text?
    let now: Date

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        if estimate.isDeliverable {
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                FlowStack(spacing: \.xSmall) {
                    if let title = estimate.title {
                        title.textLook(DeliveryPromiseLineLook.wordsLook)
                    }
                    if let arrival = estimate.arrival {
                        Text(arrival, format: DeliveryPromiseLineLook.arrivalStyle(
                            now: now,
                            calendar: calendar,
                            timeZone: timeZone
                        ))
                        .textLook(DeliveryPromiseLineLook.arrivalLook)
                    }
                    if let fee = estimate.fee {
                        PriceText(fee)
                    }
                }
                if let cutoff, let cutoffTitle {
                    FlowStack(spacing: \.xSmall) {
                        cutoffTitle
                            .textLook(DeliveryPromiseLineLook.wordsLook)
                        // Its end never shows: the line goes at the cut-off, the same moment the countdown ends.
                        CountdownFace(
                            now: now,
                            end: cutoff,
                            warning: DeliveryPromiseLineLook.cutoffWarning,
                            endedText: Text(verbatim: ""),
                            style: DeliveryPromiseLineLook.cutoffStyle
                        )
                    }
                }
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xSmall) {
                Icon(systemImage: DeliveryPromiseLineLook.unavailableSymbol, coloring: .warning)
                VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                    estimate.title?
                        .fixedSize(horizontal: false, vertical: true)
                    // Placed by their order: the app's notes are drawn as one list, never moved, added to or animated
                    // one by one, and a `Text` gives them no key of their own.
                    ForEach(Array(estimate.notes.enumerated()), id: \.offset) { _, note in
                        note
                            .textLook(DeliveryPromiseLineLook.noteLook)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .textLook(DeliveryPromiseLineLook.unavailableLook)
        }
    }
}

#Preview("Delivery promise line") {
    let day: TimeInterval = 24 * 60 * 60
    let standard = DeliveryEstimate(
        isDeliverable: true,
        title: Text(verbatim: "Standard delivery"),
        arrival: Date.now.addingTimeInterval(2 * day)...Date.now.addingTimeInterval(2 * day),
        cutoff: Date.now.addingTimeInterval(200 * 60)
    )
    let express = DeliveryEstimate(
        isDeliverable: true,
        title: Text(verbatim: "Express delivery"),
        arrival: Date.now.addingTimeInterval(day)...Date.now.addingTimeInterval(day),
        fee: Price(amount: 60, currencyCode: "INR")
    )
    ThemesPreview {
        VStack(alignment: .leading) {
            DeliveryPromiseLine(standard, alternative: express, cutoffTitle: Text(verbatim: "Order in the next"))
            DeliveryPromiseLine(standard, style: .compact, cutoffTitle: Text(verbatim: "Order in the next"))
            DeliveryPromiseLine(DeliveryEstimate(
                isDeliverable: false,
                title: Text(verbatim: "Not delivered to 744101"),
                notes: [Text(verbatim: "Try another address")]
            ))
        }
        .frame(width: 320)
    }
}
