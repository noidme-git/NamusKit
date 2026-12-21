import NamusKitCore
import NamusKitTesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A call's controls: each control's word, symbol and fill, what a tap, a toggle and a choice of where the sound goes
/// do and write, when the controls hide on a video call, and how they draw over the app's content and over a video.
@MainActor
struct CallControlsTests {
    static let english = Locale(identifier: "en_IN")

    /// A video call's controls, as a call screen's model lists them.
    static let video = [
        CallControls.Item(.mute, isOn: true),
        CallControls.Item(.speaker),
        CallControls.Item(.camera, isOn: true),
        CallControls.Item(.flipCamera),
        CallControls.Item(.end)
    ]

    /// Where the sound can go with headphones connected, in the app's words.
    static let outputs = [
        CallControls.AudioOutput(id: "receiver", title: Text(verbatim: "Phone"), systemImage: "iphone"),
        CallControls.AudioOutput(id: "speaker", title: Text(verbatim: "Speaker"), systemImage: "speaker.wave.2.fill"),
        CallControls.AudioOutput(
            id: "headphones",
            title: Text(verbatim: "Headphones"),
            systemImage: "headphones",
            isChosen: true
        )
    ]

    @Test("Each control has its own word and symbol, in the order the controls are declared")
    func faces() {
        let words = CallControls.Control.allCases.map {
            BuiltStrings.string(CallControlsLook.face(of: $0).title, in: Self.english)
        }
        #expect(words == [
            "Accept", "Decline", "End call", "Mute", "Speaker", "Camera", "Flip", "Add people", "Call again", "Close"
        ])
        #expect(CallControlsLook.face(of: .answer).systemImage == "phone.fill")
        #expect(CallControlsLook.face(of: .end).systemImage == "phone.down.fill")
        #expect(CallControlsLook.face(of: .mute).systemImage == "mic.slash.fill")
        #expect(CallControlsLook.face(of: .close).systemImage == "xmark")
        let symbols = Set(CallControls.Control.allCases.map { CallControlsLook.face(of: $0).systemImage })
        #expect(symbols.count >= 8, "a symbol is shared only in pairs: answer and call again, decline and end")
    }

    @Test("Mute is the call's own word, for the microphone, apart from the kit's Mute that silences a video or a chat")
    func muteWord() {
        let call = CallControlsLook.face(of: .mute).title
        #expect(call.key == "call-controls.mute")
        #expect(call.key != KitWords.mute.key)
        #expect(BuiltStrings.string(call, in: Self.english) == "Mute")
        if BuiltStrings.areChecked, let telugu = BuiltStrings.languages["te"] {
            #expect(BuiltStrings.string(call, in: telugu) != BuiltStrings.string(KitWords.mute, in: telugu))
        }
    }

    @Test("Accept and call again fill their shape in the answer's tone, decline and end in the end's; the rest don't")
    func fills() {
        let standard = CallControlsTokens()
        #expect(CallControlsLook.fill(of: .answer, tokens: standard) == .success)
        #expect(CallControlsLook.fill(of: .callAgain, tokens: standard) == .success)
        #expect(CallControlsLook.fill(of: .decline, tokens: standard) == .danger)
        #expect(CallControlsLook.fill(of: .end, tokens: standard) == .danger)
        for control in [CallControls.Control.mute, .speaker, .camera, .flipCamera, .addParticipant, .close] {
            #expect(CallControlsLook.fill(of: control, tokens: standard) == nil, "\(control)")
        }
        let themed = CallControlsTokens(answerTone: .accent, endTone: .warning)
        #expect(CallControlsLook.fill(of: .callAgain, tokens: themed) == .accent)
        #expect(CallControlsLook.fill(of: .decline, tokens: themed) == .warning)
    }

    @Test("Mute, speaker and camera turn something on and off; a control that doesn't is never on")
    func toggles() {
        #expect(CallControls.Control.allCases.filter(\.isToggle) == [.mute, .speaker, .camera])
        #expect(CallControls.Item(.end, isOn: true).isOn == false)
        #expect(CallControls.Item(.mute, isOn: true).isOn)
        #expect(CallControls.Item(.camera, isEnabled: false).isEnabled == false)
        #expect(CallControls.Item(.flipCamera).id == .flipCamera)
    }

    @Test("The speaker is a menu of where the sound goes while the app lists places, showing the chosen one's symbol")
    func audioMenu() {
        let speaker = CallControls.Item(.speaker)
        #expect(CallControlsLook.showsAudioMenu(for: speaker, outputs: Self.outputs))
        #expect(!CallControlsLook.showsAudioMenu(for: speaker, outputs: []), "with none listed, it's a toggle")
        #expect(!CallControlsLook.showsAudioMenu(for: CallControls.Item(.mute), outputs: Self.outputs))
        #expect(CallControlsLook.audioSymbol(outputs: Self.outputs) == "headphones")
        let noneChosen = Self.outputs.map {
            CallControls.AudioOutput(id: $0.id, title: $0.title, systemImage: $0.systemImage)
        }
        #expect(CallControlsLook.audioSymbol(outputs: noneChosen) == CallControlsLook.face(of: .speaker).systemImage)
        #expect(BuiltStrings.string(CallControlsLook.audioTitle, in: Self.english) == "Audio")
    }

    @Test("The menu reads as a button named Audio, with the chosen output's words as its value")
    func audioWords() {
        let words = AccessibilityWords(ActionTileLook.choiceAccessibility(chosen: Text(verbatim: "Headphones")))
        #expect(words.value == "Headphones")
        #expect(ActionTileLook.choiceAccessibility(chosen: nil).value == nil)
        let controls = CallControls(Self.video, audioOutputs: Self.outputs) { _ in }
        let applied = AppliedAccessibilityReading.values(in: controls.frame(width: 390))
        #expect(applied.contains(ActionTileLook.choiceAccessibility(chosen: Text(verbatim: "Headphones"))))
        let muted = ActionTileLook.accessibility(isToggle: true, isOn: true, badgeCount: 0, progress: nil)
        #expect(applied.contains(muted))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility), "each tile takes taps over the minimum area")
    }

    @Test("A tap runs the control and writes which; a toggle writes what it turns to; never the app's words")
    func taps() {
        let log = ComponentLog()
        let events = CallControlsEvents(log: log.log)
        var performed: [CallControls.Control] = []
        CallControls.tap(.end, events: events) { performed.append($0) }
        CallControls.toggle(.mute, to: false, events: events) { performed.append($0) }
        CallControls.toggle(.camera, to: true, events: events) { performed.append($0) }
        #expect(performed == [.end, .mute, .camera])
        #expect(log.written == [
            LogCoverageTests.Written(.info, "tapped control=end"),
            LogCoverageTests.Written(.info, "toggled control=mute isOn=false"),
            LogCoverageTests.Written(.info, "toggled control=camera isOn=true")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == "ui.call-controls" })
    }

    @Test("Choosing where the sound goes passes the place's identifier and writes its position, never its words")
    func choosing() {
        let log = ComponentLog()
        var chosen: [String] = []
        let events = CallControlsEvents(log: log.log)
        CallControls.choose("speaker", in: Self.outputs, events: events) { chosen.append($0) }
        #expect(chosen == ["speaker"])
        #expect(log.written == [LogCoverageTests.Written(.info, "audioOutputChosen index=1")])
        let tileLog = ComponentLog()
        let selection = HeldValue("headphones")
        let choices = Self.outputs.map { ActionTile.Choice(id: $0.id, title: $0.title, systemImage: $0.systemImage) }
        let tileEvents = ActionTileEvents(log: tileLog.log)
        ActionTile.choose("receiver", in: choices, selection: selection.binding, events: tileEvents)
        #expect(selection.value == "receiver")
        #expect(tileLog.written == [LogCoverageTests.Written(.info, "chosen index=0")])
    }

    @Test("Hiding and showing again are written at debug; hidden, they leave nothing for VoiceOver to read")
    func hiding() {
        let log = ComponentLog()
        func controls(isShown: Bool) -> some View {
            CallControls(Self.video, backdrop: .media, isShown: .constant(isShown)) { _ in }
                .environment(\.viewClock, ViewClock(ManualClock()))
                .log(log.log)
        }
        let stage = Stage(controls(isShown: true))
        stage.show(controls(isShown: false))
        stage.show(controls(isShown: true))
        #expect(log.written == [LogCoverageTests.Written(.debug, "hidden"), LogCoverageTests.Written(.debug, "shown")])
        #expect(AppliedAccessibilityReading.values(in: controls(isShown: false)).isEmpty)
    }

    @Test("Over a video the shapes take the surface over media and the words the scrim's white")
    func backdrops() {
        #expect(ActionTileLook.wordLook(over: .content) == TextRole.caption.look)
        #expect(ActionTileLook.wordLook(over: .media) == TextLook(.caption, coloring: .inherited))
        #expect(ActionTileLook.iconColoring(over: .content) == .accent)
        #expect(ActionTileLook.iconColoring(over: .media) == .inherited)
        #expect(FloatingButtonStyle.Backdrop.media.role == .overlayOnMedia)
        #expect(ActionTileLook.fillTone(isOn: false, onTone: .accent, fill: .danger) == .danger)
        #expect(ActionTileLook.fillTone(isOn: true, onTone: .accent, fill: nil) == .accent)
        #expect(ActionTileLook.fillTone(isOn: false, onTone: .accent, fill: nil) == nil)
    }

    @Test(
        "A filled control fills its circle in its tone whatever its state, the symbol in the tone's content colour",
        arguments: Theme.Family.allCases
    )
    func filledDrawn(family: Theme.Family) throws {
        let palette = family.theme.palette(for: .light)
        let theme = ResolvedTheme(theme: family.theme, settings: .standard)
        let side = Int(ActionTileTokens().diameter(in: theme)) * 2
        let tile = ActionTile(Text(verbatim: "End"), systemImage: "phone.down.fill") {}
            .drawn(over: .content, fill: .danger)
        let drawn = try ComponentDirection.draw(tile, in: family, direction: .leftToRight)
        // As an action tile that's on: the shape over the word, centred, inside the drawing's 8 points of padding.
        let symbol = PixelFrame(left: (drawn.width - side) / 2, top: 16, width: side, height: side)
        let danger = palette[.danger]
        #expect(drawn.shows(danger.fill, column: symbol.left + 4, row: symbol.centre.row), "\(family): in danger")
        let glyph = symbol.rows.contains { row in
            symbol.columns.contains { column in drawn.shows(danger.onFill, column: column, row: row) }
        }
        #expect(glyph, "\(family): the symbol in danger's content colour")
    }

    @Test(
        "They draw inside their frame over content and over a video, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func drawn(family: Theme.Family, direction: LayoutDirection) throws {
        for backdrop in FloatingButtonStyle.Backdrop.allCases {
            try ComponentDirection.expectDraws(
                CallControls(Self.video, audioOutputs: Self.outputs, backdrop: backdrop) { _ in },
                width: 390,
                // The lower half of a call screen: room for the row and for the scrim fading out above it.
                height: 420,
                family: family,
                direction: direction
            )
        }
    }

    @Test(
        "A video call's five controls sit in one row on a phone in every theme, closer together before they'd wrap",
        arguments: Theme.Family.allCases
    )
    func oneRow(family: Theme.Family) throws {
        func height(_ items: [CallControls.Item]) throws -> Int {
            let controls = CallControls(items, backdrop: .media) { _ in }.frame(width: 390)
            return try ComponentDirection.draw(controls, in: family, direction: .leftToRight).height
        }
        let one = try height([CallControls.Item(.end)])
        #expect(try height(Self.video) == one, "\(family)")
        // Six circles fit a phone's width wherever they're at most 62 points across, as at the regular density; the
        // comfortable density's 66-point circles take 396 points alone, so six wrap there.
        let theme = ResolvedTheme(theme: family.theme, settings: .standard)
        if ActionTileTokens().diameter(in: theme) * 6 <= 390 - 2 * theme.spacing.small - 5 * theme.spacing.xSmall {
            let six = Self.video + [CallControls.Item(.addParticipant)]
            #expect(try height(six) == one, "\(family): six")
        }
    }

    @Test(
        "Every control's word, in each language, stays inside a narrow phone at the largest text sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let locale = try #require(BuiltStrings.languages[sample.language])
        let ringing = [CallControls.Item(.decline), CallControls.Item(.answer)]
        let ended = [CallControls.Item(.close), CallControls.Item(.callAgain)]
        let all = CallControls.Control.allCases.map { CallControls.Item($0) }
        for items in [Self.video, ringing, ended, all] {
            try ComponentScripts.expectInside(
                CallControls(items) { _ in },
                textSize: textSize,
                locale: locale,
                width: ComponentScripts.narrowWidth
            )
        }
    }

    @Test("Their spacing comes from their tokens, over the theme's; the room around the row is the theme's alone")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = CallControlsMetrics(CallControlsTokens(), in: theme)
        #expect(standard.spacing == theme.spacing.large)
        #expect(standard.minimumSpacing == theme.spacing.xSmall)
        #expect(standard.sidePadding == theme.spacing.small)
        #expect(standard.endPadding == theme.spacing.large)
        let custom = CallControlsMetrics(CallControlsTokens(spacing: 30), in: theme)
        #expect(custom.spacing == TokenSafety.densityLength(30, otherwise: theme.spacing.large, in: theme))
        #expect(custom.sidePadding == theme.spacing.small, "the space between the tiles never pads the row")
        let tight = CallControlsMetrics(CallControlsTokens(spacing: 2), in: theme)
        #expect(tight.minimumSpacing == tight.spacing, "the tiles never draw further apart to keep one row")
    }
}
