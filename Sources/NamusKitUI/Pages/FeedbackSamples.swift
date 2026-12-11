import SwiftUI

/// The samples of the molecules that answer what people do or show how others answered: the toast, the swipe action
/// bar under a card, with its allowances and a boost under way, and the rows of a rating breakdown.
enum FeedbackSample: String, CaseIterable {
    case toast
    case toastWithAction
    case toastWithLeading
    case swipeActionBar
    case swipeActionBarCounted
    case histogramRow
    case histogramRowSelected
    case histogramRowEmpty
    case swipeActionBarBoosted
}

/// One of the feedback molecules' samples, drawn with the theme above it.
struct FeedbackSampleView: View {
    let sample: FeedbackSample

    // The samples' words are shown as they are, so they never reach the kit's String Catalog.
    private static let saved = "Saved"
    private static let added = "Added to cart"
    private static let view = "View"
    private static let arrival = "Ada sent a photo"
    private static let name = "Ada Lovelace"
    private static let width: CGFloat = 240

    var body: some View {
        switch sample {
        case .toast:
            Toast(Self.saved)
        case .toastWithAction:
            Toast(Self.added, actionTitle: Self.view, action: {})
        case .toastWithLeading:
            Toast(Self.arrival, action: {}, leading: { Avatar(Self.name, size: .small) })
        case .swipeActionBar:
            SwipeActionBar(
                actions: [
                    SwipeActionBar.Action(.undo, isEnabled: false),
                    SwipeActionBar.Action(.pass),
                    SwipeActionBar.Action(.highlight),
                    SwipeActionBar.Action(.like)
                ]
            ) { _ in }
        case .swipeActionBarCounted:
            SwipeActionBar(
                actions: [
                    SwipeActionBar.Action(.pass),
                    SwipeActionBar.Action(.highlight, quota: .limited(remaining: 3)),
                    SwipeActionBar.Action(.like),
                    SwipeActionBar.Action(.boost, quota: .limited(remaining: 0), isEnabled: false)
                ]
            ) { _ in }
        case .histogramRow:
            HistogramRow(String("5 ★"), fraction: 0.67, count: 812, bucket: 5) {}
                .frame(width: Self.width)
        case .histogramRowSelected:
            HistogramRow(String("4 ★"), fraction: 0.21, count: 254, bucket: 4, isSelected: true) {}
                .frame(width: Self.width)
        case .histogramRowEmpty:
            HistogramRow(String("1 ★"), fraction: 0, count: 0, bucket: 1)
                .frame(width: Self.width)
        case .swipeActionBarBoosted:
            SwipeActionBar(
                actions: [
                    SwipeActionBar.Action(.pass),
                    SwipeActionBar.Action(.boost, quota: .unlimited, effectProgress: 0.4),
                    SwipeActionBar.Action(.like)
                ]
            ) { _ in }
        }
    }
}
