import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct PermissionPromptTests {
    typealias Written = LogCoverageTests.Written

    static func prompt(_ status: PermissionStatus, title: Text = Text(verbatim: "Take photos")) -> some View {
        PermissionPrompt(title, systemImage: "camera.fill", status: status) {
            FeatureRow(Text(verbatim: "Share a moment"), systemImage: "photo")
        } request: {
        } openSettings: {
        }
        .frame(width: 360, height: 640)
    }

    @Test("Before the system asks it offers Continue; after a no or a part, Settings; where nothing can change, none")
    func actions() {
        #expect(PermissionPromptLook.action(for: .notDetermined) == .ask)
        #expect(PermissionPromptLook.action(for: .denied) == .openSettings)
        #expect(PermissionPromptLook.action(for: .limited) == .openSettings)
        #expect(PermissionPromptLook.action(for: .restricted) == nil)
        #expect(PermissionPromptLook.action(for: .authorized) == nil)
        #expect(PermissionPromptLook.note(for: .notDetermined) == nil)
        #expect(PermissionPromptLook.note(for: .authorized) == nil)
        for status in [PermissionStatus.denied, .limited, .restricted] {
            #expect(PermissionPromptLook.note(for: status) != nil, "\(status) says why, and what's left to do")
        }
    }

    @Test("Its button never says Allow, which is the system's word: it says Continue, then Open Settings")
    func words() {
        let ask = String(localized: PermissionPromptLook.words(for: .ask))
        let settings = String(localized: PermissionPromptLook.words(for: .openSettings))
        #expect(ask == "Continue")
        #expect(settings == "Open Settings")
        #expect(![ask, settings].contains { $0.localizedCaseInsensitiveContains("allow") })
        #expect(String(localized: PermissionPromptLook.note(for: .denied) ?? "") ==
            "It's turned off. You can turn it on in Settings.")
    }

    @Test("Continue writes the tap, then asks through the app, which shows the system's question")
    func ask() async {
        let log = ComponentLog()
        var asked = false
        await PermissionPromptLook.ask(events: PermissionPromptEvents(log: log.log)) { asked = true }
        #expect(asked)
        #expect(log.written == [Written(.info, "continueTapped")])
    }

    @Test("Open Settings writes the tap, with the status, then runs the app's way to its settings")
    func settings() {
        let log = ComponentLog()
        var opened = false
        PermissionPromptLook.openSettings(status: .denied, events: PermissionPromptEvents(log: log.log)) {
            opened = true
        }
        #expect(opened)
        #expect(log.written == [Written(.info, "settingsTapped status=denied")])
    }

    @Test("It writes the status it shows with, at notice, and each change of it, at debug")
    func logs() {
        let log = ComponentLog()
        let stage = Stage(Self.prompt(.notDetermined).log(log.log))
        stage.show(Self.prompt(.denied).log(log.log))
        let own = log.written.filter { !$0.message.hasPrefix("footnote") }
        #expect(own.contains(Written(.notice, "shown status=notDetermined")))
        #expect(own.contains(Written(.debug, "statusChanged from=notDetermined to=denied")))
        #expect(log.written.allSatisfy { LogCoverageTests.hasEntryShape($0.message) })
    }

    @Test("VoiceOver reads the title as a heading first, skips the symbol, then the reasons and the action")
    func reading() {
        let applied = AppliedAccessibilityReading.values(in: Self.prompt(.notDetermined))
        #expect(applied.contains(PermissionPromptLook.titleAccessibility))
        #expect(PermissionPromptLook.titleAccessibility.traits == .isHeader)
        #expect(applied.contains(PermissionPromptLook.symbolAccessibility))
        #expect(PermissionPromptLook.symbolAccessibility.isHidden)
    }

    @Test(
        "Its title starts at the leading edge, and it draws inside its frame, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let prompt = Self.prompt(.denied, title: ComponentDirection.probe(ComponentDirection.red))
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: prompt,
            family: family,
            direction: direction
        )
        try ComponentDirection.expectDraws(
            Self.prompt(.denied),
            width: 360,
            height: 640,
            family: family,
            direction: direction
        )
    }

    @Test(
        "Its title in each script shows whole, wrapping at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            PermissionPrompt(title, systemImage: "camera.fill", status: .notDetermined) {
                EmptyView()
            } request: {
            } openSettings: {
            }
            .frame(height: 900)
        }
    }
}
