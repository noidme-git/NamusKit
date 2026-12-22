import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct FileCardTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = FileCardLook

    /// The file's name: what the log never holds.
    static let name = "Lease agreement 2026 final signed copy.pdf"
    static let detail = Text(verbatim: "PDF · 12 pages · 2.4 MB")
    static let nothing: () -> Void = {}

    static func card(
        transfer: TransferState = .complete,
        direction: TransferOverlay.Direction = .download,
        onOpen: @escaping () -> Void = nothing,
        onStart: @escaping () -> Void = nothing,
        log: Log = .disabled
    ) -> some View {
        FileCard(
            name,
            detail: detail,
            systemImage: "doc.richtext",
            transfer: transfer,
            direction: direction,
            onOpen: onOpen,
            onStartTransfer: onStart
        )
        .frame(width: 320)
        .log(log)
    }

    /// The card keeps the transfer's control in place, so it hears the file arrive: once it draws nothing, it must
    /// take no room, its space after the file's name included.
    @Test("On a card the transfer's control takes its space after the file while it draws, and no room once complete")
    func transferSpace() throws {
        func width(_ transfer: TransferState, spacing: CGFloat) -> Int? {
            let nothing = Self.nothing
            let overlay = TransferOverlay(transfer, onStart: nothing, onCancel: nothing, onRetry: nothing)
                .drawn(on: .card(spacing: spacing))
            return OffscreenDrawing.image(of: overlay.theme(.solid), scale: 1)?.width
        }
        #expect(width(.complete, spacing: 12) == nil, "no room at all")
        let control = try #require(width(.failed, spacing: 0))
        #expect(width(.failed, spacing: 12) == control + 12)
    }

    @Test("On a card the transfer's control needs no shade: a tinted button, where over media it floats on the shade")
    func backdrop() {
        #expect(TransferBackdrop.media.buttonStyle == .floating(over: .media))
        #expect(TransferBackdrop.media.isShaded)
        #expect(TransferBackdrop.media.spacing == 0, "over media it sits on the picture")
        #expect(TransferBackdrop.card(spacing: 8).buttonStyle == .secondary)
        #expect(!TransferBackdrop.card(spacing: 8).isShaded)
        #expect(TransferBackdrop.card(spacing: 8).spacing == 8)
    }

    @Test("A tap opens the file through the app, written at info, never its name")
    func opens() {
        let log = ComponentLog()
        var opened = 0
        Look.open(events: FileCardEvents(log: log.log)) { opened += 1 }
        #expect(opened == 1)
        #expect(log.written == [Written(.info, "opened")])
    }

    @Test("VoiceOver hears one button by the file's name, with the line about it as its value")
    func accessibility() {
        let words = AccessibilityWords(Look.accessibility(name: Self.name, detail: Self.detail))
        #expect(words.label == Self.name)
        #expect(words.value == "PDF · 12 pages · 2.4 MB")
        #expect(Look.accessibility(name: Self.name, detail: Self.detail).traits == .isButton)
        #expect(words.inputLabels == [Self.name], "Voice Control answers to the file's name")
    }

    @Test("Drawn, a double tap on the card opens it; a download beside it is a button of its own")
    func drawn() throws {
        let log = ComponentLog()
        var opened = 0
        var started = 0
        let transfer = TransferState.notStarted(byteCount: 2_400_000)
        let card = DrawnAccessibility(Self.card(
            transfer: transfer,
            onOpen: { opened += 1 },
            onStart: { started += 1 },
            log: log.log
        ))
        #expect(card.applied.contains(Look.accessibility(name: Self.name, detail: Self.detail)))
        #expect(card.applied.contains(TransferOverlayLook(state: transfer, direction: .download).accessibility))
        try card.activate { $0 == Look.accessibility(name: Self.name, detail: Self.detail) }
        #expect(opened == 1)
        try card.activate { $0 == TransferOverlayLook(state: transfer, direction: .download).accessibility }
        #expect(started == 1)
        #expect(log.written.contains(Written(.info, "opened")))
        #expect(!log.written.contains { $0.message.contains("Lease") })
    }

    @Test("Once the file is on the device, the card draws no transfer control")
    func complete() {
        let applied = AppliedAccessibilityReading.values(in: Self.card(transfer: .complete))
        #expect(applied.contains(Look.accessibility(name: Self.name, detail: Self.detail)))
        #expect(!applied.contains { AccessibilityWords($0).label == "Download" })
    }

    @Test(
        "It draws in each direction, in every theme, waiting and moving",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        // Room around them for an elevated theme's shadow under the transfer's button.
        let both = VStack(spacing: 8) {
            Self.card(transfer: .notStarted(byteCount: 2_400_000))
            Self.card(transfer: .transferring(progress: 0.4), direction: .upload)
        }
        .padding(20)
        try ComponentDirection.expectDraws(both, width: 360, height: 240, family: family, direction: direction)
    }

    @Test("At the largest text size it stays inside a narrow screen", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            FileCard(Self.name, detail: Self.detail, transfer: .failed, onOpen: Self.nothing),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("The space between its parts comes from the file card tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(FileCardSpacing(FileCardTokens(), in: theme).spacing == theme.spacing.small)
        let custom = FileCardSpacing(FileCardTokens(spacing: 6), in: theme)
        #expect(custom.spacing == TokenSafety.length((6 * theme.density.scale).rounded()))
        #expect(FileCardTokens(spacing: 4).overridden(by: FileCardTokens()).spacing == 4)
    }
}
