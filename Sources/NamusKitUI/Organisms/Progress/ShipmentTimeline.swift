import NamusKitCore
import SwiftUI

/// A shipment's tracking: when it arrives, the items in it, a problem the carrier reported at the stage it has reached,
/// its stages, and a way to ask for help.
///
/// ```swift
/// ShipmentTimeline(
///     order.stages,
///     arrival: Text("Arriving tomorrow"),
///     items: order.items.map(\.photo)
/// ) {
///     showHelp()
/// }
/// ```
///
/// The tracking is drawn on the theme's card surface. The stages show as a ``StatusTimeline``: each stage's marker,
/// title and date, and its detail on a tap. A stage's exception shows above them, in a warning ``Banner``, while its
/// stage is the latest one reached, whether or not the stage failed, so people see what's wrong now; once the
/// shipment moves past that stage, the problem is history and no longer shows. The arrival is the app's words, such
/// as "Arriving tomorrow" or "Delivered on 3 December", and the items are the photos of the products in it, in a row
/// that scrolls sideways when they don't fit.
///
/// VoiceOver reads the arrival as a heading, then each item's photo by the label the app gave it, the problem, the
/// stages as the timeline's "History", and the help button, "Need help?". The problem's banner stays quiet as the
/// tracking appears: it's read in its place. A problem that arrives while the tracking shows, after none or at another
/// stage, is announced, by moving VoiceOver to its words, unless the app sets `bannerAnnounces(.never)`; new words at
/// the same stage show in the same banner. The words wrap at every text size, and the layout mirrors in right-to-left
/// languages. It looks the way ``ShipmentTimelineTokens`` and the theme say: the space around its parts on its card
/// and between them, and the side of each item's photo.
///
/// It writes to the log under "ui.shipment-timeline": at notice, as it appears, the latest stage reached, with its
/// number and status; at warning, a problem as it shows, with its stage's number; at info, a tap on help. It never
/// writes the arrival, the stages' words or the problem's. The stages write their own entries under the timeline's
/// category, and the problem's banner under the banner's.
///
/// Don't use it for a process that isn't a delivery, such as an application's status: that's a ``StatusTimeline``.
///
/// - Made of: the arrival in a text role, a ``LoadedImage`` for each item, a warning ``Banner``, a ``StatusTimeline``,
///   and a `Button` in the ``TextButtonStyle``, inside a ``TextMarkRoom``, on the card `surface(_:)`.
/// - Used by: an app's order tracking, returns and cancellations.
public struct ShipmentTimeline: View {
    private let stages: [ShipmentStage]
    private let arrival: Text?
    private let items: [ImageReference]
    private let onHelp: (() -> Void)?

    /// Creates a shipment's tracking.
    ///
    /// - Parameters:
    ///   - stages: The shipment's stages, in order, oldest first.
    ///   - arrival: When it arrives, or arrived, in the app's words; none by default.
    ///   - items: The photos of the products in it; none by default.
    ///   - onHelp: What a tap on "Need help?" does; nil, the default, shows no help button.
    public init(
        _ stages: [ShipmentStage],
        arrival: Text? = nil,
        items: [ImageReference] = [],
        onHelp: (() -> Void)? = nil
    ) {
        self.stages = stages
        self.arrival = arrival
        self.items = items
        self.onHelp = onHelp
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.bannerAnnouncement) private var announcement
    @EnvironmentLog private var log
    @State private var problems = ShipmentTimelineLook.ProblemArrivals()

    /// The shipment's tracking, on its card.
    public var body: some View {
        let metrics = ShipmentTimelineMetrics(theme.components.shipmentTimeline, in: theme)
        let problem = ShipmentTimelineLook.problem(in: stages)
        VStack(alignment: .leading, spacing: metrics.spacing) {
            if let arrival {
                arrival
                    .textRole(.headline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .viewAccessibility(ShipmentTimelineLook.arrivalAccessibility)
            }
            if !items.isEmpty {
                itemPhotos(metrics)
            }
            if let problem {
                // Each problem that arrives is a banner of its own, newly shown, so it announces itself.
                Banner(problem.words, systemImage: ShipmentTimelineLook.problemSymbol, tone: .warning)
                    .bannerAnnounces(problems.announcement(for: problem, asked: announcement))
                    .id(problems.banner(for: problem))
            }
            StatusTimeline(stages.map(\.step))
            if let onHelp {
                Button(ShipmentTimelineLook.helpTitle) {
                    ShipmentTimelineLook.help(events: ShipmentTimelineEvents(log: log), action: onHelp)
                }
                .buttonStyle(TextButtonStyle())
            }
        }
        .textMarkRoom()
        .padding(metrics.padding)
        .surface(.card)
        .onAppear {
            let events = ShipmentTimelineEvents(log: log)
            events.shown(latest: StatusTimelineLook.latest(of: stages.map(\.step)))
            if let problem {
                events.problemShown(stage: problem.index + 1)
            }
            problems.shows(problem)
        }
        // By its stage, never its words, which the app may build again unequal to the same words.
        .onChange(of: problem?.index) {
            if let problem {
                ShipmentTimelineEvents(log: log).problemShown(stage: problem.index + 1)
            }
            problems.shows(problem)
        }
    }

    /// The items' photos, side by side, scrolling sideways when they don't fit, each keyed by its own photo.
    private func itemPhotos(_ metrics: ShipmentTimelineMetrics) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: metrics.spacing) {
                ForEach(ShipmentTimelineLook.keyed(items)) { item in
                    LoadedImage(item.reference)
                        .frame(width: metrics.itemSide, height: metrics.itemSide)
                }
            }
        }
        .scrollIndicators(.hidden)
    }
}

#Preview {
    @Previewable @State var asked = 0
    let day: TimeInterval = 24 * 60 * 60
    let placed = Date.now.addingTimeInterval(-2 * day)
    ShipmentTimeline(
        [
            ShipmentStage(ProgressStep(id: "placed", title: Text(verbatim: "Placed"), date: placed, status: .complete)),
            ShipmentStage(
                ProgressStep(id: "out", title: Text(verbatim: "Out for delivery"), date: .now, status: .current),
                exception: Text(verbatim: "Delivery attempted. We'll try again tomorrow.")
            ),
            ShipmentStage(ProgressStep(id: "delivered", title: Text(verbatim: "Delivered"), status: .upcoming))
        ],
        arrival: Text(verbatim: "Arriving tomorrow")
    ) {
        asked += 1
    }
    .padding()
}
