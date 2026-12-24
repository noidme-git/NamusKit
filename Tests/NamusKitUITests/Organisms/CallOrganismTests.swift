import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// Action tiles, a call's header and a calls list's rows.
@MainActor
struct CallOrganismTests {
    static let moment = Date(timeIntervalSince1970: 1_796_000_000)

    @Test("A tile is a button, or a toggle selected while on, with its count or progress after its word")
    func tileWords() {
        let button = ActionTileLook.accessibility(isToggle: false, isOn: false, badgeCount: 0, progress: nil)
        #expect(button.traits == [])
        #expect(button.value == nil)
        let turnedOn = ActionTileLook.accessibility(isToggle: true, isOn: true, badgeCount: 0, progress: nil)
        #expect(turnedOn.traits == [.isToggle, .isSelected])
        let off = ActionTileLook.accessibility(isToggle: true, isOn: false, badgeCount: 0, progress: nil)
        #expect(off.traits == .isToggle)
        #expect(ActionTileLook.accessibility(isToggle: false, isOn: false, badgeCount: 3, progress: nil).englishValue
            == "3")
        let boost = ActionTileLook.accessibility(isToggle: false, isOn: false, badgeCount: 3, progress: 0.4)
        #expect(boost.value == PercentReading.spokenValue(0.4))
    }

    @Test("A tile is read by its word, takes taps over the minimum area, and Voice Control answers to the word")
    func tileTarget() {
        let tile = ActionTile(Text(verbatim: "Mute"), systemImage: "mic.slash.fill", isOn: .constant(true))
        let applied = AppliedAccessibilityReading.values(in: tile)
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        let toggle = ActionTileLook.accessibility(isToggle: true, isOn: true, badgeCount: 0, progress: nil)
        #expect(applied.contains(toggle))
    }

    @Test("Activating a tile, as VoiceOver's double tap does, runs its tap as a touch does; a disabled one never acts")
    func tileActivation() throws {
        let log = ComponentLog()
        var taps = 0
        try DrawnAccessibility(ActionTile(Text(verbatim: "Flip"), systemImage: "camera") { taps += 1 }.log(log.log))
            .activate()
        #expect(taps == 1)
        #expect(log.written == [Written(.info, "tapped")])
        let isOn = HeldValue(false)
        try DrawnAccessibility(ActionTile(Text(verbatim: "Mute"), systemImage: "mic.slash.fill", isOn: isOn.binding))
            .activate()
        #expect(isOn.value)
        var disabledTaps = 0
        try DrawnAccessibility(
            ActionTile(Text(verbatim: "Flip"), systemImage: "camera") { disabledTaps += 1 }.disabled(true)
        )
        .activate()
        #expect(disabledTaps == 0)
    }

    /// The tile played its haptic on every change of `isOn`, so a call muted from the system's call screen, or from
    /// another device, buzzed with no touch.
    @Test("A toggle tile's haptic plays on the person's tap, as VoiceOver's activation makes it; an app's change, none")
    func tileHapticFollowsThePerson() async throws {
        let isOn = HeldValue(false)
        func tile() -> some View {
            ActionTile(Text(verbatim: "Mute"), systemImage: "mic.slash.fill", isOn: isOn.binding)
        }
        let drawn = DrawnAccessibility(tile())
        #expect(drawn.appliedHaptics == [.selection])
        isOn.value = true
        drawn.show(tile())
        isOn.value = false
        drawn.show(tile())
        #expect(drawn.playedHaptics.isEmpty, "the app muted, then unmuted: nothing a person did")
        try drawn.activate()
        await settle()
        drawn.draw()
        #expect(isOn.value)
        #expect(drawn.playedHaptics == [.selection], "the person's own tap")
    }

    @Test("A tile's symbol shape grows with the text, up to twice its size, and keeps to the 2-point grid")
    func tileSize() throws {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let diameter = ActionTileTokens().diameter(in: theme)
        #expect(diameter == ActionTileTokens.standardDiameter)
        #expect(ActionTileLook.growth.scaled(diameter, textScale: 5) <= diameter * 2)
        #expect(ActionTileTokens(diameter: 61).diameter(in: theme).truncatingRemainder(dividingBy: 2) == 0)
        #expect(ActionTileLook.shape(.square, in: theme) == .roundedRectangle(radius: theme.corners.medium))
        #expect(ActionTileLook.shape(.circle, in: theme) == .circle)
    }

    @Test(
        "A square tile takes the theme's medium corners, the tiles' radius, in every theme",
        arguments: Theme.Family.allCases
    )
    func squareCorners(family: Theme.Family) {
        let theme = ResolvedTheme(theme: family.theme, settings: .standard)
        #expect(ActionTileLook.shape(.square, in: theme) == .roundedRectangle(radius: theme.corners.medium))
        #expect(ActionTileLook.shape(.plain, in: theme) == .circle)
    }

    @Test(
        "A tile that's on fills its shape in its tone, the symbol in the tone's content colour; off, it isn't filled",
        arguments: Theme.Family.allCases
    )
    func tileOnDrawn(family: Theme.Family) throws {
        let palette = family.theme.palette(for: .light)
        let theme = ResolvedTheme(theme: family.theme, settings: .standard)
        let side = Int(ActionTileTokens().diameter(in: theme)) * 2
        func drawn(isOn: Bool, style: ActionTile.Style = .circle, tone: Tone? = nil) throws -> Pixels {
            let word = Text(verbatim: "Mute")
            let tile = ActionTile(word, systemImage: "mic.slash.fill", isOn: .constant(isOn), style: style)
                .componentTokens(\.actionTile, ActionTileTokens(onTone: tone))
            return try ComponentDirection.draw(tile, in: family, direction: .leftToRight)
        }
        // The symbol's shape sits over the word, centred, inside the drawing's 8 points of padding, at 2 pixels a
        // point: a point just inside its leading edge, and one inside a square's corner but outside a circle.
        let filled = try drawn(isOn: true)
        let symbol = PixelFrame(left: (filled.width - side) / 2, top: 16, width: side, height: side)
        let edge = (column: symbol.left + 4, row: symbol.centre.row)
        let corner = (column: symbol.left + side / 8, row: symbol.top + side / 8)
        let accent = palette[.accent]
        #expect(filled.shows(accent.fill, column: edge.column, row: edge.row), "\(family): filled in the accent")
        #expect(filled.shows(accent.fill, column: corner.column, row: corner.row) == false, "\(family): a circle")
        let glyph = symbol.rows.contains { row in
            symbol.columns.contains { column in filled.shows(accent.onFill, column: column, row: row) }
        }
        #expect(glyph, "\(family): the symbol in the accent's content colour")
        let square = try drawn(isOn: true, style: .square)
        #expect(square.shows(accent.fill, column: corner.column, row: corner.row), "\(family): a square fills it")
        let success = try drawn(isOn: true, tone: .success)
        let tone = palette[.success].fill
        #expect(success.shows(tone, column: edge.column, row: edge.row), "\(family): in the tokens' tone")
        let off = try drawn(isOn: false)
        #expect(off.shows(accent.fill, column: edge.column, row: edge.row) == false, "\(family): off, on the surface")
    }

    @Test("Each form takes its word as a key, a resource, a string or a Text")
    func titleForms() {
        let resource = LocalizedStringResource("Mute", bundle: #bundle)
        let word = String("Mute")
        for tile in [
            ActionTile(resource, systemImage: "mic.slash.fill") {},
            ActionTile(word, systemImage: "mic.slash.fill") {},
            ActionTile(resource, systemImage: "mic.slash.fill", isOn: .constant(true)),
            ActionTile(word, systemImage: "mic.slash.fill", isOn: .constant(true))
        ] {
            let applied = AppliedAccessibilityReading.values(in: tile)
            #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        }
    }

    @Test("A tap writes \"tapped\"; a toggle writes what it turns to; its word is never written")
    func tileLogs() {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        let taps = HeldValue(0)
        ActionTile.tap(events: ActionTileEvents(log: log)) { taps.value += 1 }
        let isOn = HeldValue(false)
        ToggleEvents(log: log, category: ActionTileEvents.category).toggle(isOn.binding)
        #expect(taps.value == 1)
        #expect(isOn.value)
        #expect(sink.entries.map(\.message) == ["tapped", "toggled isOn=true"])
        #expect(sink.entries.allSatisfy { $0.category == "ui.action-tile" })
    }

    @Test("A call's header reads the name as a heading in a group that keeps each line")
    func headerWords() {
        #expect(CallHeaderLook.accessibility.element == .container)
        #expect(CallHeaderLook.nameAccessibility.traits == .isHeader)
        let applied = AppliedAccessibilityReading.values(in: CallHeader("Ada", status: Text(verbatim: "Ringing…")))
        #expect(applied.contains(CallHeaderLook.nameAccessibility))
        #expect(applied.contains(CallHeaderLook.accessibility))
    }

    @Test("A call's words follow its direction: an incoming call nobody answered is missed, an outgoing one unanswered")
    func callWords() {
        let english = Locale(identifier: "en_IN")
        func words(_ direction: CallSummary.Direction, _ outcome: CallSummary.Outcome, video: Bool = false) -> String {
            let call = CallSummary(id: "1", name: "Ada", direction: direction, hasVideo: video, outcome: outcome,
                                   date: Self.moment)
            return BuiltStrings.string(CallRowLook(call).words, in: english)
        }
        #expect(words(.incoming, .missed, video: true) == "Missed video call")
        #expect(words(.incoming, .unanswered) == "Missed voice call")
        #expect(words(.outgoing, .missed) == "Unanswered voice call")
        #expect(words(.outgoing, .cancelled) == "Cancelled voice call")
        #expect(words(.incoming, .declined, video: true) == "Declined video call")
        #expect(words(.incoming, .answered) == "Incoming voice call")
        #expect(words(.outgoing, .answered, video: true) == "Outgoing video call")
    }

    @Test("A missed call shows a filled symbol as well as its tone; others an arrow for their direction")
    func callSymbols() {
        func look(_ direction: CallSummary.Direction, _ outcome: CallSummary.Outcome, video: Bool = false)
            -> CallRowLook {
            CallRowLook(CallSummary(id: "1", name: "Ada", direction: direction, hasVideo: video, outcome: outcome,
                                    date: Self.moment))
        }
        #expect(look(.incoming, .missed).isMissed)
        #expect(look(.incoming, .missed).systemImage == "arrow.down.left.circle.fill")
        #expect(look(.incoming, .answered).systemImage == "arrow.down.left")
        #expect(look(.outgoing, .unanswered).systemImage == "arrow.up.right")
        #expect(!look(.outgoing, .unanswered).isMissed)
        #expect(look(.incoming, .answered, video: true).kindSymbol == "video.fill")
        #expect(look(.incoming, .answered).kindSymbol == "phone.fill")
    }

    @Test("A row reads its parts in turn, with Info among its actions, and takes taps over the minimum area")
    func rowWords() {
        let accessibility = CallRowLook.accessibility
        #expect(accessibility.actions.map(\.name.english) == ["Info"])
        #expect(accessibility.actions.first?.action.value(as: CallRowLook.Action.self) == .info)
        #expect(BuiltStrings.string(CallRowLook.times(3), in: Locale(identifier: "en_IN")) == "3 times")
        let call = CallSummary(id: "1", name: "Ada", direction: .incoming, outcome: .missed, callCount: 3,
                               date: Self.moment)
        let applied = AppliedAccessibilityReading.values(in: CallRow(call, onCall: {}, onInfo: {}))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        #expect(applied.contains(accessibility))
        #expect(applied.contains { $0.inputLabels.first?.spokenEnglish == "Info" })
    }

    @Test("A call back writes the call's identifier redacted, Info writes that; never the name or the date")
    func rowLogs() {
        let sink = InMemoryLogSink()
        let events = CallRowEvents(log: Log(category: "app", sink: sink))
        let ran = HeldValue<[String]>([])
        let call = CallSummary(id: "Kq3-call", name: "Kq3 Ada", direction: .incoming, outcome: .missed,
                               date: Self.moment)
        CallRow.call(call, events: events) { ran.value.append("call") }
        CallRow.showInfo(events: events) { ran.value.append("info") }
        #expect(ran.value == ["call", "info"])
        #expect(sink.entries.map(\.message) == ["tapped id=<redacted>", "infoTapped"])
        #expect(sink.entries.allSatisfy { !$0.message.contains("Kq3") })
    }

    @Test(
        "A row puts the picture at the leading edge: the left, or the right right to left, in every theme",
        arguments: Theme.Family.allCases
    )
    func rowMirrors(family: Theme.Family) throws {
        let call = CallSummary(id: "mirror", name: "Ada", direction: .incoming, outcome: .answered, date: Self.moment)
        let picture = family.theme.personColors(hue: PersonColor.hue(for: call.colorSeed), in: .light).background
        for direction in [LayoutDirection.leftToRight, .rightToLeft] {
            let view = CallRow(call, onCall: {}, onInfo: {})
                .frame(width: 320)
                .theme(family.theme)
                .environment(\.colorScheme, .light)
                .environment(\.layoutDirection, direction)
                .environment(\._accessibilityReduceTransparency, true)
            let pixels = try #require(OffscreenDrawing.image(of: view).flatMap(Pixels.init))
            let third = pixels.width / 3
            let left = pixels.count(of: picture, inColumns: 0..<third)
            let right = pixels.count(of: picture, inColumns: (pixels.width - third)..<pixels.width)
            if direction == .leftToRight {
                #expect(left > 0 && right == 0, "\(family)")
            } else {
                #expect(right > 0 && left == 0, "\(family)")
            }
        }
    }

    @Test("Their tokens change the theme's for them alone")
    func tokens() {
        #expect(ActionTileTokens().resolvedOnTone == .accent)
        #expect(CallHeaderTokens().resolvedAvatarSize == .extraLarge)
        #expect(CallHeaderTokens().resolvedNameTextRole == .display)
        #expect(CallRowTokens().resolvedMissedTone == .danger)
        #expect(CallRowTokens().resolvedAvatarSize == .medium)
        let components = Theme.Components(
            actionTile: ActionTileTokens(onTone: .success),
            callHeader: CallHeaderTokens(avatarSize: .large),
            callRow: CallRowTokens(missedTone: .warning)
        )
        #expect(components.overriddenNames == ["actionTile", "callHeader", "callRow"])
    }
}
