import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// What the app's actions on a voice search overlay were asked, as the tests stand in for the app.
@MainActor
final class VoiceSearchActions {
    /// The actions run, by name, first first.
    private(set) var ran: [String] = []

    /// Notes that `name` ran.
    func run(_ name: String) {
        ran.append(name)
    }
}

@MainActor
struct VoiceSearchOverlayTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = VoiceSearchOverlayLook

    /// Every phase, each with the app's words.
    static let phases: [VoiceSearchPhase] = [
        .listening(prompt: Text(verbatim: "Say what you're looking for")),
        .hearing(transcript: Text(verbatim: "red running shoes")),
        .processing(Text(verbatim: "Searching")),
        .noSpeech(Text(verbatim: "Didn't catch that")),
        .failed(Text(verbatim: "Voice search isn't working right now")),
        .denied
    ]

    /// An overlay in `phase`, whose actions note themselves in `actions`, as wide as a phone.
    static func overlay(
        _ phase: VoiceSearchPhase,
        actions: VoiceSearchActions = VoiceSearchActions(),
        languages: [MenuAction] = []
    ) -> some View {
        VoiceSearchOverlay(
            phase: phase,
            levels: [0.2, 0.6, 0.9, 0.4, 0.1],
            language: Text(verbatim: "English (India)"),
            languages: languages,
            stopTitle: Text(verbatim: "Stop listening"),
            onStop: { actions.run("stop") },
            onCancel: { actions.run("cancel") },
            onRetry: { actions.run("retry") },
            denied: { Text(verbatim: "Allow the microphone in Settings") }
        )
        .frame(width: 360, height: 560)
    }

    @Test("Each phase has a name of the kit's own for the log, never the app's words or what it heard")
    func names() {
        #expect(Self.phases.map(\.kind.name) == ["listening", "hearing", "processing", "noSpeech", "failed", "denied"])
    }

    /// The transcript changes as the person speaks: moving VoiceOver to it read it again and again.
    @Test("A new phase moves VoiceOver to its words once; hearing doesn't: its transcript is read when people go to it")
    func focus() {
        #expect(Self.phases.map { Look.movesFocus(to: $0.kind) } == [true, false, true, true, true, false])
    }

    @Test("Listening and hearing show the bars and Stop; processing a spinner; no speech and a failure Try Again")
    func parts() {
        #expect(Self.phases.map { Look.parts(of: $0.kind) } == [
            [.bars, .stop], [.bars, .stop], [.spinner], [.retry], [.retry], [.denied]
        ])
    }

    @Test("The bars show the levels as they come, and stand still where motion is reduced")
    func bars() {
        let levels = [0.2, 0.9]
        #expect(Look.liveLevels(levels, motion: .standard) == levels)
        #expect(Look.liveLevels(levels, motion: .calm) == levels)
        #expect(Look.liveLevels(levels, motion: .reduced) == nil, "still: drawn as a quiet row that doesn't move")
    }

    @Test("A phase shown is written at debug by its name; denied at warning too; never the app's words")
    func phaseWritten() {
        let log = ComponentLog()
        let events = VoiceSearchOverlayEvents(log: log.log)
        for phase in Self.phases {
            Look.shown(phase.kind, events: events)
        }
        #expect(log.written == [
            Written(.debug, "phase name=listening"),
            Written(.debug, "phase name=hearing"),
            Written(.debug, "phase name=processing"),
            Written(.debug, "phase name=noSpeech"),
            Written(.debug, "phase name=failed"),
            Written(.debug, "phase name=denied"),
            Written(.warning, "denied")
        ])
    }

    @Test("Stop, cancel, Try Again and a language each run the app's action, written at info first")
    func actions() {
        let log = ComponentLog()
        let events = VoiceSearchOverlayEvents(log: log.log)
        let actions = VoiceSearchActions()
        Look.stop(events: events) { actions.run("stop") }
        Look.cancel(events: events) { actions.run("cancel") }
        Look.retry(events: events) { actions.run("retry") }
        let languages = [
            MenuAction(id: "en", String("English (India)")) { actions.run("en") },
            MenuAction(id: "hi", String("Hindi")) { actions.run("hi") }
        ]
        Look.chooseLanguage("hi", in: languages, events: events)
        #expect(actions.ran == ["stop", "cancel", "retry", "hi"])
        #expect(log.written == [
            Written(.info, "stopped"),
            Written(.info, "cancelled"),
            Written(.info, "retried"),
            Written(.info, "languageChosen index=1")
        ])
    }

    /// The menu ran the language it was handed, and wrote nothing, even where the app's languages no longer held it.
    @Test("A language the app's languages no longer hold runs nothing, and nothing is written")
    func languageGone() {
        let log = ComponentLog()
        let actions = VoiceSearchActions()
        let languages = [MenuAction(id: "en", String("English (India)")) { actions.run("en") }]
        Look.chooseLanguage("hi", in: languages, events: VoiceSearchOverlayEvents(log: log.log))
        #expect(actions.ran.isEmpty)
        #expect(log.written.isEmpty)
    }

    @Test("Drawn, VoiceOver's escape cancels, as Close does; Close and Stop are named, Stop by the app's words")
    func drawn() throws {
        let actions = VoiceSearchActions()
        let log = ComponentLog()
        let drawn = DrawnAccessibility(Self.overlay(Self.phases[0], actions: actions).log(log.log))
        let names = drawn.applied.compactMap { $0.label.words?.spokenEnglish }
        #expect(names.contains("Close") && names.contains("Stop listening"))
        try drawn.escape()
        #expect(actions.ran == ["cancel"])
        let own = log.sink.entries.filter { $0.category == VoiceSearchOverlayEvents.category }.map(Written.init)
        #expect(own.contains(Written(.info, "cancelled")))
        let failed = AppliedAccessibilityReading.values(in: Self.overlay(Self.phases[4]))
        #expect(!failed.contains { $0.label.words?.spokenEnglish == "Stop listening" }, "nothing to stop")
    }

    @Test("Denied shows the app's own view in place of the phase's words, with Close still there")
    func denied() {
        let values = AppliedAccessibilityReading.values(in: Self.overlay(.denied))
        #expect(values.contains { $0.label.words?.spokenEnglish == "Close" })
        #expect(!values.contains { $0.label.words?.spokenEnglish == "Stop listening" })
    }

    @Test(
        "It draws whole in every theme and phase, from the leading edge in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        for phase in Self.phases {
            try ComponentDirection.expectDraws(
                Self.overlay(phase).padding(20),
                width: 400,
                height: 600,
                family: family,
                direction: direction
            )
        }
    }

    /// The overlay drew on the system's sheet background in every theme, while the kit's other sheets take the
    /// theme's. A sheet's background shows only once it's presented, so this reads the kit's code, as its "Used by"
    /// checks do.
    @Test("Shown in a sheet, it's drawn on the theme's sheet surface, as the kit's other sheets are")
    func sheetSurface() throws {
        let components = Set(try DocumentationTests.components().map(\.name))
        let uses = ComponentUses(files: try KitSources.files(withExtension: "swift"), components: components)
        #expect(uses.users(ofInternal: "sheetSurface").contains("VoiceSearchOverlay"))
    }

    /// The words sat in the title role with nothing to scroll them: words longer than the sheet, as a long transcript
    /// or failure at the largest text sizes are, ran off its bottom, and Stop or Try Again went with them.
    @Test("In a short sheet its words scroll, and Close and Stop stay inside it, whatever the phase")
    func shortSheet() throws {
        let long = Text(verbatim: String(repeating: "red running shoes with a wide toe box for long runs ", count: 6))
        for phase in [VoiceSearchPhase.listening(prompt: long), .hearing(transcript: long), .failed(long)] {
            try ComponentScripts.expectInside(
                VoiceSearchOverlay(
                    phase: phase,
                    levels: [0.4, 0.8],
                    language: Text(verbatim: "English (India)"),
                    stopTitle: Text(verbatim: "Stop listening"),
                    onStop: {},
                    onCancel: {},
                    onRetry: {},
                    denied: { EmptyView() }
                )
                .frame(height: 420),
                textSize: .accessibility5,
                width: ComponentScripts.narrowWidth,
                phase.kind.name
            )
        }
    }

    @Test("At the largest text size it stays inside a narrow screen", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        for phase in Self.phases {
            try ComponentScripts.expectInside(
                VoiceSearchOverlay(
                    phase: phase,
                    levels: [0.4, 0.8],
                    language: Text(verbatim: "English (India)"),
                    stopTitle: Text(verbatim: "Stop listening"),
                    onStop: {},
                    onCancel: {},
                    onRetry: {},
                    denied: { Text(verbatim: "Allow the microphone in Settings") }
                ),
                textSize: textSize,
                width: ComponentScripts.narrowWidth
            )
        }
    }
}
