import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ComposerTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = ComposerLook

    /// The draft's words: what a person might type, which the log never holds.
    static let draft = "Meet at the station at six"

    static let quote = QuoteSummary(
        author: Text(verbatim: "Asha"),
        colorSeed: "asha",
        content: .available(kind: .text, excerpt: Text(verbatim: "Where are you?"))
    )

    /// An app's action that does nothing, for the attach and camera buttons.
    static let nothing: () -> Void = {}

    /// A recording on hold, 21 seconds long.
    static let paused = RecordingPhase.paused(length: .seconds(21))

    /// What VoiceOver hears of the composer's attach button.
    static var attach: ViewAccessibility {
        IconButton(Text(Look.attachWords), systemImage: Look.attachSymbol) {}.accessibility
    }

    /// What VoiceOver hears of the composer's camera button.
    static var camera: ViewAccessibility {
        IconButton(Text(KitWords.camera), systemImage: Look.cameraSymbol) {}.accessibility
    }

    /// A composer with `text` typed, its buttons, and the app's send button.
    static func composer(
        _ text: String = "",
        readOnlyReason: Text? = nil,
        log: Log = .disabled
    ) -> some View {
        Composer(
            "Message",
            text: .constant(text),
            readOnlyReason: readOnlyReason,
            onAttach: Self.nothing,
            onCamera: Self.nothing
        ) {
        } recording: {
        } send: {
            SendButton(mode: text.isEmpty ? .record : .send) {}
        }
        .frame(width: 360)
        .log(log)
    }

    @Test("Attach and the camera run the app's actions, written at info, never the draft")
    func buttons() {
        let log = ComponentLog()
        let events = ComposerEvents(log: log.log)
        var ran: [String] = []
        Look.tap(.attach, events: events) { ran.append("attach") }
        Look.tap(.camera, events: events) { ran.append("camera") }
        #expect(ran == ["attach", "camera"])
        #expect(log.written == [Written(.info, "attachTapped"), Written(.info, "cameraTapped")])
    }

    @Test("The camera shows beside an empty draft, and makes room for the words once something is typed")
    func camera() {
        #expect(Look.showsCamera(""))
        #expect(Look.showsCamera("  \n"))
        #expect(!Look.showsCamera(Self.draft))
    }

    @Test("Drawn, the attach and camera buttons are named; typing hides the camera, and Send stays")
    func drawn() {
        let empty = AppliedAccessibilityReading.values(in: Self.composer())
        #expect(empty.contains(Self.attach))
        #expect(empty.contains(Self.camera))
        let typed = AppliedAccessibilityReading.values(in: Self.composer(Self.draft))
        #expect(typed.contains(Self.attach))
        #expect(!typed.contains(Self.camera))
        #expect(!typed.isEmpty)
    }

    @Test("Without the app's actions it shows no attach or camera button")
    func withoutButtons() {
        let plain = Composer("Message", text: .constant("")) {
        } recording: {
        } send: {
            SendButton(mode: .record) {}
        }
        .frame(width: 360)
        let applied = AppliedAccessibilityReading.values(in: plain)
        #expect(!applied.contains(Self.attach))
        #expect(!applied.contains(Self.camera))
    }

    @Test("Read only, the reason takes the field's place: no field, no buttons, written at notice")
    func readOnly() {
        let log = ComponentLog()
        let reason = Text(verbatim: "Only admins can send messages")
        let stage = Stage(Self.composer(readOnlyReason: reason, log: log.log))
        let applied = AppliedAccessibilityReading.values(in: Self.composer(readOnlyReason: reason))
        #expect(!applied.contains(Self.attach))
        #expect(!applied.contains(Self.camera))
        stage.show(Self.composer(log: log.log))
        #expect(log.written.contains(Written(.notice, "readOnly on=true")))
        #expect(log.written.contains(Written(.notice, "readOnly on=false")))
        #expect(!log.written.contains { $0.message.contains("admins") })
    }

    @Test("A recording takes the field's place, with the send button beside it; its coming and going is written")
    func recording() {
        let log = ComponentLog()
        func composer(isRecording: Bool, into sink: Log) -> some View {
            Composer("Message", text: .constant(""), onAttach: Self.nothing, onCamera: Self.nothing) {
            } recording: {
                if isRecording {
                    RecordingBar(phase: Self.paused, onDelete: {})
                }
            } send: {
                SendButton(mode: .send) {}
            }
            .frame(width: 360)
            .log(sink)
        }
        let applied = AppliedAccessibilityReading.values(in: composer(isRecording: true, into: .disabled))
        #expect(!applied.contains(Self.attach), "the field and its buttons give way to the recording")
        #expect(applied.contains(RecordingBarLook.statusAccessibility(Self.paused, now: .now)))
        let stage = Stage(composer(isRecording: false, into: log.log))
        stage.show(composer(isRecording: true, into: log.log))
        stage.show(composer(isRecording: false, into: log.log))
        #expect(log.written.filter { $0.message.hasPrefix("recording") } == [
            Written(.debug, "recording shown=true"),
            Written(.debug, "recording shown=false")
        ])
    }

    @Test("The app's accessory shows above the field; its coming and going is written, never what it holds")
    func accessory() {
        let log = ComponentLog()
        func composer(isReplying: Bool) -> some View {
            Composer("Message", text: .constant(Self.draft)) {
                if isReplying {
                    QuoteBar(Self.quote) {}
                }
            } recording: {
            } send: {
                SendButton(mode: .send) {}
            }
            .frame(width: 360)
            .log(log.log)
        }
        let stage = Stage(composer(isReplying: false))
        stage.show(composer(isReplying: true))
        stage.show(composer(isReplying: false))
        #expect(log.written.filter { $0.message.hasPrefix("accessory") } == [
            Written(.debug, "accessory shown=true"),
            Written(.debug, "accessory shown=false")
        ])
        #expect(!log.written.contains { $0.message.contains("Asha") || $0.message.contains("station") })
    }

    @Test("The field's focus is written under the composer's own category")
    func focus() {
        let log = ComponentLog()
        FieldEvents(log: log.log, category: ComposerEvents.category).focusChanged(isFocused: true)
        #expect(log.sink.entries.map(\.category) == [ComposerEvents.category])
        #expect(ComposerEvents.category == "ui.composer")
    }

    @Test(
        "It draws in each direction, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        // Room around it for an elevated theme's shadow under its bar.
        try ComponentDirection.expectDraws(
            Self.composer(Self.draft).padding(20),
            width: 400,
            height: 160,
            family: family,
            direction: direction
        )
    }

    @Test("At the largest text size it stays inside a narrow screen", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            Composer("Message", text: .constant(Self.draft), onAttach: Self.nothing, onCamera: Self.nothing) {
                QuoteBar(Self.quote) {}
            } recording: {
            } send: {
                SendButton(mode: .send) {}
            }
            .padding(20),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("Its padding, spacing and how many lines the field grows to come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ComposerMetrics(ComposerTokens(), in: theme)
        #expect(standard.padding == theme.spacing.small)
        #expect(standard.spacing == theme.spacing.xSmall)
        #expect(standard.maximumLines == 6)
        let custom = ComposerMetrics(ComposerTokens(padding: 12, spacing: 4, maximumLines: 3), in: theme)
        #expect(custom.padding == TokenSafety.length((12 * theme.density.scale).rounded()))
        #expect(custom.spacing == TokenSafety.length((4 * theme.density.scale).rounded()))
        #expect(custom.maximumLines == 3)
        #expect(ComposerMetrics(ComposerTokens(maximumLines: 0), in: theme).maximumLines == 1)
        #expect(ComposerTokens().overridden(by: ComposerTokens(maximumLines: 4)) == ComposerTokens(maximumLines: 4))
    }
}
