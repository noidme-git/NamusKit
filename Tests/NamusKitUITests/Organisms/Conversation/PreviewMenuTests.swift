import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A held view's menu over the screen: its preview stays where the view was, or moves just enough, or shrinks, for its
/// reactions over it and its actions under it, which line up with its nearer edge; it lifts, then opens, unless motion
/// is reduced; and each way it closes runs what was chosen once it has gone and writes how it closed.
@MainActor
struct PreviewMenuTests {
    typealias Written = LogCoverageTests.Written

    /// A phone's room, under its status bar and over its home indicator.
    static let room = CGRect(x: 0, y: 59, width: 390, height: 751)
    /// A message in the room's left half.
    static let bubble = CGRect(x: 16, y: 300, width: 240, height: 60)

    /// Copy and a destructive Delete, each adding its identifier to `runs` as it runs.
    static func actions(runs: HeldValue<[String]>) -> [MenuAction] {
        [
            MenuAction(id: "copy", String("Copy"), systemImage: "doc.on.doc") { runs.value.append("copy") },
            MenuAction(id: "delete", String("Delete"), systemImage: "trash", role: .destructive) {
                runs.value.append("delete")
            }
        ]
    }

    /// The menu's layer over a phone's screen, opened under Reduce Motion so it shows at once, each close adding what
    /// it would run once the menu has gone to `closes`.
    static func layer(
        actions: [MenuAction],
        closes: HeldValue<[(@MainActor () -> Void)?]>,
        log: Log = .disabled
    ) -> some View {
        let held = PreviewMenuLook.Held(view: bubble, item: bubble)
        return PreviewMenuLayer(held: held, placesOverItem: true, actions: actions, reactions: nil) { afterwards in
            closes.value.append(afterwards)
        } preview: {
            Text(verbatim: "See you at 5")
        }
        .environment(\.forcedAccessibility, .reducesMotion)
        .frame(width: 390, height: 844)
        .log(log)
    }

    @Test("Where the reactions and the actions fit around it, the preview stays where the view was")
    func stays() {
        let placement = PreviewMenuLook.placement(item: Self.bubble, in: Self.room, above: 56, below: 200)
        #expect(placement == PreviewMenuLook.Placement(preview: Self.bubble, scale: 1, edge: .leading))
    }

    @Test("Near the top it moves down just enough for the reactions, near the bottom up just enough for the actions")
    func movesJustEnough() {
        let high = CGRect(x: 16, y: 70, width: 240, height: 60)
        #expect(PreviewMenuLook.placement(item: high, in: Self.room, above: 56, below: 200).preview.minY == 115)
        let low = CGRect(x: 16, y: 700, width: 240, height: 60)
        let raised = PreviewMenuLook.placement(item: low, in: Self.room, above: 56, below: 200)
        #expect(raised.preview == CGRect(x: 16, y: 550, width: 240, height: 60))
        #expect(raised.scale == 1)
    }

    @Test("Taller than the room left between the reactions and the actions, it shrinks to fit, never below a quarter")
    func shrinks() {
        let tall = CGRect(x: 0, y: 59, width: 390, height: 990)
        let shrunk = PreviewMenuLook.placement(item: tall, in: Self.room, above: 56, below: 200)
        #expect(shrunk.scale == 0.5)
        #expect(shrunk.preview.minY == 115)
        #expect(shrunk.preview.height == 495)
        #expect(shrunk.preview.midX == tall.midX, "it keeps its centre")
        let towering = CGRect(x: 0, y: 59, width: 390, height: 4000)
        #expect(PreviewMenuLook.placement(item: towering, in: Self.room, above: 56, below: 200).scale == 0.25)
    }

    @Test("It lines up with the side the view is nearer, and stays inside the room sideways")
    func edges() {
        let outgoing = CGRect(x: 134, y: 300, width: 240, height: 60)
        #expect(PreviewMenuLook.placement(item: outgoing, in: Self.room, above: 0, below: 0).edge == .trailing)
        let overhanging = CGRect(x: 300, y: 300, width: 200, height: 60)
        #expect(PreviewMenuLook.placement(item: overhanging, in: Self.room, above: 0, below: 0).preview.minX == 190)
    }

    @Test("The reactions sit over the preview and the actions under it, each lined up with its edge, inside the room")
    func parts() {
        let left = PreviewMenuLook.placement(item: Self.bubble, in: Self.room, above: 56, below: 200)
        let reactions = CGSize(width: 300, height: 48)
        let actions = CGSize(width: 200, height: 132)
        #expect(
            PreviewMenuLook.reactionsCentre(size: reactions, placement: left, gap: 8, in: Self.room)
                == CGPoint(x: 166, y: 209)
        )
        #expect(
            PreviewMenuLook.actionsCentre(size: actions, placement: left, gap: 8, in: Self.room)
                == CGPoint(x: 116, y: 375)
        )
        let right = PreviewMenuLook.placement(
            item: CGRect(x: 134, y: 300, width: 240, height: 60),
            in: Self.room,
            above: 56,
            below: 200
        )
        #expect(PreviewMenuLook.partMinX(width: 200, placement: right, in: Self.room) == 174, "its right edges line up")
        #expect(PreviewMenuLook.partMinX(width: 300, placement: right, in: Self.room) == 74)
        #expect(PreviewMenuLook.partMinX(width: 380, placement: right, in: Self.room) == 0, "kept inside the room")
    }

    @Test("Where it shows in a sheet of its own, the item is drawn in the middle of it, the rest of its view around it")
    func start() {
        let sheet = CGRect(x: 0, y: 0, width: 600, height: 800)
        let item = CGRect(x: 10, y: 500, width: 200, height: 100)
        let alone = PreviewMenuLook.Held(view: item, item: item)
        #expect(PreviewMenuLook.start(alone, in: sheet, placesOverItem: true) == alone)
        let middle = CGRect(x: 200, y: 350, width: 200, height: 100)
        #expect(PreviewMenuLook.start(alone, in: sheet, placesOverItem: false) == .init(view: middle, item: middle))
        let row = PreviewMenuLook.Held(view: CGRect(x: 0, y: 500, width: 600, height: 120), item: item)
        #expect(
            PreviewMenuLook.start(row, in: sheet, placesOverItem: false)
                == .init(view: CGRect(x: 190, y: 350, width: 600, height: 120), item: middle)
        )
    }

    @Test("It lifts, then the menu shows; under Reduce Motion nothing lifts; with VoiceOver the menu shows at once")
    func opening() {
        let open = PreviewMenuLook.opening
        #expect(open(false, false) == PreviewMenuLook.Opening(lifts: true, menuWaitsForLift: true))
        #expect(open(true, false) == PreviewMenuLook.Opening(lifts: false, menuWaitsForLift: false))
        #expect(open(false, true) == PreviewMenuLook.Opening(lifts: true, menuWaitsForLift: false))
        #expect(PreviewMenuLook.lift(isLifted: true, reducesMotion: false) == PreviewMenuLook.liftScale)
        #expect(PreviewMenuLook.lift(isLifted: true, reducesMotion: true) == 1)
        #expect(PreviewMenuLook.lift(isLifted: false, reducesMotion: false) == 1)
    }

    @Test("An action reads in the main text colour, a destructive one in danger")
    func actionLook() {
        #expect(PreviewMenuLook.actionLook(role: nil).coloring == .primary)
        #expect(PreviewMenuLook.actionLook(role: .cancel).coloring == .primary)
        #expect(PreviewMenuLook.actionLook(role: .destructive).coloring == .tone(.danger))
        #expect(PreviewMenuLook.actionLook(role: nil).role == .body)
    }

    @Test("A choice runs once the menu has gone, its place written first; one no longer there runs and writes nothing")
    func choose() {
        let log = ComponentLog()
        let runs = HeldValue<[String]>([])
        let actions = Self.actions(runs: runs)
        let events = PreviewMenuEvents(log: log.log)
        let afterwards = PreviewMenuLook.choose("delete", in: actions, events: events)
        #expect(runs.value.isEmpty, "it runs once the menu has gone")
        #expect(log.written.isEmpty, "its place is written as it runs")
        afterwards()
        #expect(runs.value == ["delete"])
        #expect(log.written == [Written(.info, "actionChosen index=1")])
        PreviewMenuLook.choose("forward", in: actions, events: events)()
        #expect(runs.value == ["delete"], "nothing run for an action the menu doesn't hold")
        #expect(log.written == [Written(.info, "actionChosen index=1")], "and nothing written")
    }

    @Test("A reaction chosen, or taken back, sets the person's own, then closes the menu")
    func reaction() {
        let mine = HeldValue<ReactionSummary.Content?>(nil)
        let closes = HeldValue(0)
        let selection = PreviewMenuLook.reactionSelection(mine.binding) { closes.value += 1 }
        selection.wrappedValue = .emoji("👍")
        #expect(mine.value == .emoji("👍"))
        selection.wrappedValue = nil
        #expect(mine.value == nil)
        #expect(closes.value == 2)
    }

    @Test("What runs once the menu has gone runs once")
    func afterwards() {
        let runs = HeldValue(0)
        let afterwards = PreviewMenuAfterwards()
        afterwards.next = { runs.value += 1 }
        afterwards.run()
        afterwards.run()
        #expect(runs.value == 1)
    }

    @Test("VoiceOver's escape closes it with nothing to run, and it writes that it showed and how it closed")
    func escape() throws {
        let log = ComponentLog()
        let closes = HeldValue<[(@MainActor () -> Void)?]>([])
        let layer = Self.layer(actions: Self.actions(runs: HeldValue([])), closes: closes, log: log.log)
        let drawn = DrawnAccessibility(layer)
        try drawn.escape { $0 == PreviewMenuLook.accessibility }
        #expect(closes.value.map { $0 == nil } == [true])
        #expect(log.written == [Written(.notice, "shown"), Written(.notice, "dismissed reason=escape")])
    }

    @Test("The dimmed screen's Close closes it, as a tap outside does")
    func outside() throws {
        let log = ComponentLog()
        let closes = HeldValue<[(@MainActor () -> Void)?]>([])
        let layer = Self.layer(actions: Self.actions(runs: HeldValue([])), closes: closes, log: log.log)
        let drawn = DrawnAccessibility(layer)
        try drawn.activate(named: "Close")
        #expect(closes.value.count == 1)
        #expect(log.written.last == Written(.notice, "dismissed reason=outside"))
    }

    /// The menu ran its actions on a copy of the kit's runner: it wrote the place as the person chose, then handed the
    /// action back to run, so its place and its run were apart, the menu's closing between them.
    @Test("An action closes the menu, and once it has gone runs through the kit's one runner: its place, then the run")
    func action() throws {
        let log = ComponentLog()
        let runs = HeldValue<[String]>([])
        let actions = Self.actions(runs: runs)
        let closes = HeldValue<[(@MainActor () -> Void)?]>([])
        let drawn = DrawnAccessibility(Self.layer(actions: actions, closes: closes, log: log.log))
        try drawn.activate { $0 == MenuActionButton.accessibility(actions[1]) }
        #expect(runs.value.isEmpty, "not while the menu shows")
        #expect(
            log.written == [Written(.notice, "shown"), Written(.notice, "dismissed reason=action")],
            "its place is written as it runs, not while the menu shows"
        )
        let afterwards = try #require(closes.value.first ?? nil)
        afterwards()
        #expect(runs.value == ["delete"])
        #expect(log.written == [
            Written(.notice, "shown"),
            Written(.notice, "dismissed reason=action"),
            Written(.info, "actionChosen index=1")
        ])
    }

    @Test("VoiceOver reads a group it escapes from, the actions by their titles, then Close, and never the preview")
    func accessibility() {
        let actions = Self.actions(runs: HeldValue([]))
        let values = AppliedAccessibilityReading.values(
            in: Self.layer(actions: actions, closes: HeldValue([]))
        )
        #expect(values.contains(PreviewMenuLook.accessibility))
        #expect(values.contains(PreviewMenuLook.backdropAccessibility))
        #expect(values.contains(PreviewMenuLook.previewAccessibility))
        #expect(actions.allSatisfy { values.contains(MenuActionButton.accessibility($0)) })
        #expect(PreviewMenuLook.backdropAccessibility.label.words?.spokenEnglish == "Close")
        #expect(PreviewMenuLook.backdropAccessibility.sortPriority == -1, "read after the menu's choices")
        #expect(PreviewMenuLook.partAccessibility(isShown: false) == .hidden, "unseen as the view lifts, and unread")
        #expect(PreviewMenuLook.partAccessibility(isShown: true) == ViewAccessibility(isHidden: false))
    }
}
