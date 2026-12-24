import NamusKitUITesting
import Testing
@testable import NamusKitUI

/// The outcome template's success: its check draws in and the theme's success haptic plays the first time a success
/// shows, whether it's the first status or one that settles, and never again, as when people come back to the screen;
/// and never for a success the app says people look back on.
@MainActor
struct OutcomeTemplateSuccessTests {
    @Test("The first success a screen shows celebrates: its check draws in and the success haptic plays")
    func firstSuccessCelebrates() {
        #expect(OutcomeTemplateLook.celebrates(.success, hasCelebrated: false, celebratesSuccess: true))
    }

    @Test("A success the screen already celebrated, as when people come back to it, stays still and quiet")
    func onlyOnce() {
        #expect(!OutcomeTemplateLook.celebrates(.success, hasCelebrated: true, celebratesSuccess: true))
    }

    @Test("A success the app says people look back on, such as an order's result from its history, shows still")
    func lookedBackOnStaysStill() {
        #expect(!OutcomeTemplateLook.celebrates(.success, hasCelebrated: false, celebratesSuccess: false))
        #expect(OutcomeTemplateLook.symbolIsDrawn(.success, hasCelebrated: false, celebratesSuccess: false))
    }

    @Test("A failure or a pending outcome never celebrates", arguments: [OutcomeStatus.failure, .pending])
    func othersNeverCelebrate(status: OutcomeStatus) {
        #expect(!OutcomeTemplateLook.celebrates(status, hasCelebrated: false, celebratesSuccess: true))
        #expect(!OutcomeTemplateLook.celebrates(status, hasCelebrated: true, celebratesSuccess: true))
    }

    @Test("Only a success's check waits to be drawn in; a cross or a clock shows at once")
    func whatIsDrawn() {
        #expect(!OutcomeTemplateLook.symbolIsDrawn(.success, hasCelebrated: false, celebratesSuccess: true))
        #expect(OutcomeTemplateLook.symbolIsDrawn(.success, hasCelebrated: true, celebratesSuccess: true))
        #expect(OutcomeTemplateLook.symbolIsDrawn(.failure, hasCelebrated: false, celebratesSuccess: true))
        #expect(OutcomeTemplateLook.symbolIsDrawn(.pending, hasCelebrated: false, celebratesSuccess: true))
    }

    @Test("Its check draws in through the theme's motion, and its haptic is the theme's success haptic")
    func throughTheOwners() throws {
        let file = try #require(
            try KitSources.files(withExtension: "swift").first { $0.path == "Templates/Flows/OutcomeTemplate.swift" }
        )
        let code = KitSources.code(of: file.text)
        #expect(code.contains(".motionSymbolDraw(isDrawn:"))
        #expect(code.contains(".haptic(.success,"))
        #expect(!code.contains(".symbolEffect("))
    }

    @Test("A success still reads its symbol's name, \"Success\", while its check waits to be drawn in")
    func readsWhileDrawing() {
        let spoken = AppliedAccessibilityReading.values(
            in: OutcomeTemplate(String("Order placed"), status: .success).frame(width: 390, height: 640)
        )
        .compactMap(\.spokenGivenLabel)
        #expect(spoken.contains("Success"))
    }
}
