import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// Draws a ``LocationLine`` in each status, then taps it through the seam its button calls, and returns what it
    /// writes: the status it showed, never the app's words.
    static func driveLocationLine(_ log: Log) -> [Written] {
        // Drawing it writes nothing, in any status; a tap goes through the seam its button calls.
        for status in LocationLine.Status.allCases {
            _ = Stage(LocationLine(appText, status: status) {}.log(log))
        }
        LocationLine.tap(.notServiceable, events: LocationLineEvents(log: log)) {}
        return [Written(.info, "tapped status=notServiceable")]
    }

    /// Draws a ``DisclosureRow`` closed and open, and the system's group in ``DisclosureRowStyle``, then opens and
    /// closes it through the seam its button calls, and returns what it writes: whether it opened, never its words.
    static func driveDisclosureRow(_ log: Log) -> [Written] {
        // Drawing it writes nothing, open or closed; a tap goes through the seam its button calls.
        for isExpanded in [false, true] {
            _ = Stage(DisclosureRow(appText, isExpanded: .constant(isExpanded)) { Text(appText) }.log(log))
        }
        _ = Stage(
            DisclosureGroup(appText) { Text(appText) }
                .disclosureGroupStyle(DisclosureRowStyle())
                .log(log)
        )
        let isExpanded = HeldValue(false)
        let events = DisclosureRowEvents(log: log)
        _ = DisclosureRowLook.toggle(isExpanded.binding, motion: .standard, events: events)
        _ = DisclosureRowLook.toggle(isExpanded.binding, motion: .standard, events: events)
        return [
            Written(.info, "expanded"),
            Written(.info, "collapsed")
        ]
    }

    /// Draws a ``PromotionTile`` in each of its states, then taps it through the seam its button calls, and returns
    /// what it writes: its place in the row, never the app's words.
    static func drivePromotionTile(_ log: Log) -> [Written] {
        // Drawing it writes nothing, in any state; a tap goes through the seam its button calls.
        let words = Text(verbatim: appText)
        let states: [(isApplied: Bool, reason: Text?)] = [(false, nil), (true, nil), (false, words)]
        for (isApplied, reason) in states {
            let tile = PromotionTile(
                words,
                headline: words,
                detail: words,
                systemImage: appText,
                isApplied: isApplied,
                unavailableReason: reason,
                index: 2
            ) {}
            _ = Stage(tile.log(log))
        }
        PromotionTileLook.open(index: 2, events: PromotionTileEvents(log: log)) {}
        return [Written(.info, "opened index=2")]
    }

    /// Draws a ``DeliveryPromiseLine`` full, with a cut-off still to come, then compact, then one that can't deliver,
    /// and returns what it writes: how many options it shows and whether a cut-off shows, never a date, a fee or the
    /// app's words.
    static func driveDeliveryPromiseLine(_ log: Log) -> [Written] {
        let words = Text(verbatim: appText)
        // A cut-off that never passes, so the line shows it whenever the test runs.
        let estimate = DeliveryEstimate(
            isDeliverable: true,
            title: words,
            arrival: AccessibilityCoverageTests.moment...AccessibilityCoverageTests.moment,
            cutoff: .distantFuture,
            fee: Price(amount: 40, currencyCode: "INR"),
            notes: [words]
        )
        _ = Stage(DeliveryPromiseLine(estimate, alternative: estimate, cutoffTitle: words).log(log))
        _ = Stage(DeliveryPromiseLine(estimate, style: .compact, cutoffTitle: words).log(log))
        _ = Stage(DeliveryPromiseLine(DeliveryEstimate(isDeliverable: false, title: words, notes: [words])).log(log))
        return [
            Written(.debug, "shown options=2 hasCutoff=true"),
            Written(.debug, "shown options=1 hasCutoff=false"),
            Written(.debug, "shown options=1 hasCutoff=false")
        ]
    }

    /// Draws a ``GeneratedAnswerCard`` done, with the app's text as its disclosure, answer, rating and citation, which
    /// writes its phase, then chooses the rating and taps Try Again through the seams its buttons call, and returns
    /// what it writes.
    static func driveGeneratedAnswerCard(_ log: Log) -> [Written] {
        let feedback = [MenuAction(id: appText, Text(verbatim: appText), systemImage: "hand.thumbsup") {}]
        _ = Stage(
            GeneratedAnswerCard(
                disclosure: Highlight(Text(verbatim: appText)),
                phase: .done(Text(verbatim: appText)),
                feedback: feedback,
                onRetry: {},
                citations: { Text(verbatim: appText) }
            )
            .frame(width: 360)
            .log(log)
        )
        let events = GeneratedAnswerCardEvents(log: log)
        GeneratedAnswerCardLook.rate(appText, in: feedback, events: events)
        GeneratedAnswerCardLook.retry(events: events) {}
        return [Written(.debug, "phase name=done"), Written(.info, "rated index=0"), Written(.info, "retried")]
    }

    /// Draws a ``Turntable`` of frames identified with the app's text, which writes nothing until its frames load,
    /// then writes that the app gave too many and them loaded, and a drag and a swipe that turned it, through the seams
    /// its gesture and its accessibility call, and returns what it writes.
    static func driveTurntable(_ log: Log) -> [Written] {
        let frames = [ImageReference(id: appText), ImageReference(id: appText + "-2")]
        _ = Stage(Turntable(frames: frames, label: Text(verbatim: appText)).frame(width: 320, height: 320).log(log))
        let events = TurntableEvents(log: log)
        events.tooManyFrames(TurntableLook.band(of: TurntableLook.maximumFrames + 1))
        events.loaded(TurntableLook.band(of: frames.count))
        TurntableLook.ended(from: 0, at: 1, events: events)
        _ = TurntableLook.adjusted(1, by: .increment, count: frames.count, events: events)
        return [
            Written(.warning, "tooManyFrames frames=upToSeventyTwo"),
            Written(.debug, "loaded frames=upToTwelve"),
            Written(.info, "turned"),
            Written(.info, "turned")
        ]
    }
}
