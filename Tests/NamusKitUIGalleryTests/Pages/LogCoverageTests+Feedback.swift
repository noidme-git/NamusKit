import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension LogCoverageTests {
    /// What one of the feedback samples writes, as ``duty(of:)`` asks.
    static func feedbackDuty(of sample: FeedbackSample) -> Duty {
        switch sample {
        case .toast, .toastWithAction, .toastWithLeading:
            .writes(.toast)
        case .swipeActionBar, .swipeActionBarCounted, .swipeActionBarBoosted:
            .writes(.swipeActionBar)
        case .histogramRow, .histogramRowSelected, .histogramRowEmpty:
            .writes(.histogramRow)
        case .cardStack, .cardStackEmpty:
            .writes(.cardStack)
        }
    }

    /// Swipes the one card of a ``CardStack`` away, undoes it, asks for an undo there's none of, then drags a card
    /// past its threshold and lets a short drag go, and returns what it writes.
    static func driveCardStack(_ log: Log) -> [Written] {
        struct Card: Identifiable {
            let id: String
        }
        let state = CardStackState<String>()
        func deck() -> some View {
            CardStack([Card(id: appText)], state: state, directions: [.right: .like]) { _ in
            } onNeedsMore: {
            } card: { card in
                Text(verbatim: card.id)
            } empty: {
                Text(verbatim: appText)
            }
            .log(log)
        }
        let stage = Stage(deck())
        state.swipe(.right)
        stage.show(deck())
        state.undo()
        stage.show(deck())
        state.undo()
        stage.show(deck())
        let events = CardStackEvents(log: log)
        let threshold: CGFloat = 100
        func dragged(_ width: CGFloat) -> CardDrag {
            CardDrag().changed(translation: CGSize(width: width, height: 0), threshold: threshold, directions: [.right])
        }
        let armed = dragged(120)
        CardStackLook.writeChange(from: CardDrag(), to: armed, events: events)
        let short = dragged(20)
        _ = CardStackLook.release(short, predictedEnd: .zero, threshold: threshold, events: events)
        return [
            Written(.info, "swiped direction=right action=like source=app item=<redacted>"),
            Written(.debug, "prefetchRequested remaining=0"),
            Written(.notice, "emptied"),
            Written(.info, "undone item=<redacted>"),
            Written(.warning, "undoUnavailable"),
            Written(.debug, "dragBegan"),
            Written(.debug, "thresholdCrossed direction=right"),
            Written(.debug, "returned")
        ]
    }

    static func driveHistogramRow(_ log: Log) -> [Written] {
        func row(isSelected: Bool) -> some View {
            HistogramRow(appText, fraction: 0.5, count: 7, bucket: 5, isSelected: isSelected) {}
                .log(log)
        }
        let stage = Stage(row(isSelected: false))
        stage.show(row(isSelected: true))
        HistogramRowLook.tap(bucket: 5, events: HistogramRowEvents(log: log)) {}
        return [
            Written(.debug, "selected bucket=5 isSelected=true"),
            Written(.info, "tapped bucket=5")
        ]
    }

    static func driveSwipeActionBar(_ log: Log) -> [Written] {
        let custom = SwipeActionBar.Kind.custom(id: appText, systemImage: appText, title: Text(verbatim: appText))
        func bar(isEnabled: Bool, highlightsLeft: Int, customQuota: Quota?) -> some View {
            SwipeActionBar(
                actions: [
                    SwipeActionBar.Action(.pass),
                    SwipeActionBar.Action(.highlight, quota: .limited(remaining: highlightsLeft), isEnabled: isEnabled),
                    SwipeActionBar.Action(custom, quota: customQuota, effectProgress: 0.5, isEnabled: isEnabled)
                ]
            ) { _ in }
            .log(log)
        }
        let stage = Stage(bar(isEnabled: true, highlightsLeft: 3, customQuota: nil))
        stage.show(bar(isEnabled: false, highlightsLeft: 3, customQuota: nil))
        stage.show(bar(isEnabled: false, highlightsLeft: 2, customQuota: nil))
        stage.show(bar(isEnabled: false, highlightsLeft: 0, customQuota: .unlimited))
        let events = SwipeActionBarEvents(log: log)
        SwipeActionBarLook.tap(.like, events: events) { _ in }
        SwipeActionBarLook.tap(custom, events: events) { _ in }
        return [
            Written(.debug, "enabled kind=highlight isEnabled=false"),
            Written(.debug, "enabled kind=custom id=<redacted> isEnabled=false"),
            Written(.debug, "quota kind=highlight band=none"),
            Written(.debug, "quota kind=custom id=<redacted> band=unlimited"),
            Written(.info, "actionTapped kind=like"),
            Written(.info, "actionTapped kind=custom id=<redacted>")
        ]
    }

    static func driveToast(_ log: Log) -> [Written] {
        let presentation = ToastShown()
        // A new binding each time, as an app's state gives one, so the drawing sees that what it reads changed.
        func item() -> Binding<ToastShown.Item?> {
            Binding(get: { presentation.item }, set: { presentation.item = $0 })
        }
        func screen() -> some View {
            Color.clear
                .toast(item: item()) { _ in
                    Toast(appText, actionTitle: appText) {}
                }
                .environment(\.announcer, Announcer { _ in })
                .log(log)
        }
        presentation.item = ToastShown.Item(id: 1)
        let stage = Stage(screen())
        presentation.item = ToastShown.Item(id: 2)
        stage.show(screen())
        presentation.item = nil
        stage.show(screen())
        ToastLook.act(events: ToastEvents(log: log), dismissal: nil) {}
        return [
            Written(.notice, "shown edge=bottom action=true"),
            Written(.debug, "announced spoken=true"),
            Written(.notice, "dismissed reason=replaced"),
            Written(.notice, "shown edge=bottom action=true"),
            Written(.debug, "announced spoken=true"),
            Written(.notice, "dismissed reason=app"),
            Written(.info, "actionTapped")
        ]
    }
}
