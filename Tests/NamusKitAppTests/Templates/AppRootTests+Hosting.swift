#if os(macOS)
import AppKit
import NamusKitCore
import NamusKitTesting
import SwiftUI
import Testing
@testable import NamusKitApp

/// The root in a window, as a scene shows it, drawn and let run so its hooks run: it starts the app and registers its
/// scene once for the scene's life, whichever screen it shows.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct AppRootHostingTests {
    let journal = Journal()
    let sink = InMemoryLogSink()

    /// What the model wrote under `category` that starts with `prefix`.
    func entries(_ category: String, startingWith prefix: String) -> [String] {
        sink.entries.filter { $0.category == category && $0.message.hasPrefix(prefix) }.map(\.message)
    }

    @Test("Going from the ring to the content, the root starts the app once and keeps its scene registered")
    func progressToContent() async {
        let model = AppModel(modules: [TestModule(id: "main", journal: journal)], log: testLog(sink))
        let window = HostedRoot(AppRoot(model: model, theme: .solid) { Text(verbatim: "Content") })
        defer { window.close() }
        #expect(await window.eventually { RootScreen(model) == .content })
        await window.settle()

        #expect(entries("app.root", startingWith: "showing the ") == [
            "showing the progress screen", "showing the content screen"
        ])
        #expect(journal.entries(startingWith: "start") == ["start main"])
        #expect(entries("app.lifecycle", startingWith: "retry began").isEmpty)
        #expect(model.scenes.count == 1)
        #expect(entries("app.scenes", startingWith: "a scene closed").isEmpty)
    }

    @Test("A required module that fails leaves the failure screen up, and nothing is tried again until asked")
    func failureStays() async {
        let model = AppModel(
            modules: [TestModule(id: "needed", journal: journal, body: { _ in throw TestFailure.refused })],
            requiredModules: ["needed"],
            log: testLog(sink)
        )
        let window = HostedRoot(AppRoot(model: model, theme: .solid) { Text(verbatim: "Content") })
        defer { window.close() }
        #expect(await window.eventually { RootScreen(model) == .failure(canRetry: true) })
        await window.settle()

        #expect(entries("app.root", startingWith: "showing the ") == [
            "showing the progress screen", "showing the failure screen"
        ])
        #expect(journal.entries(startingWith: "start") == ["start needed"])
        #expect(entries("app.lifecycle", startingWith: "retry began").isEmpty)
        #expect(model.scenes.count == 1)
    }
}

/// A root in a window off screen, never shown or made key, where its hooks run as they do on screen once it's drawn and
/// the main actor is let run: it appears, runs its tasks and follows the model's changes.
@MainActor
private final class HostedRoot {
    private let window: NSWindow
    private let host: NSView

    init(_ root: some View) {
        host = NSHostingView(rootView: root)
        window = NSWindow(
            contentRect: CGRect(x: -20_000, y: -20_000, width: 390, height: 640),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.frame = CGRect(x: 0, y: 0, width: 390, height: 640)
    }

    /// Lets the main actor run what drawing the root queued, such as the root's task and the model's start-up, drawing
    /// it before each check, until `condition` holds: NamusKitCoreTesting's `eventually`, so the suite's time limit
    /// ends a wait for what never comes.
    func eventually(_ condition: () -> Bool) async -> Bool {
        await NamusKitCoreTesting.eventually {
            draw()
            return condition()
        }
    }

    /// Draws the root and lets the main actor run for NamusKitCoreTesting's settle window, then draws it again, for a
    /// check that something didn't happen: a hook that runs again as the root is drawn, or work the model goes on with.
    func settle() async {
        draw()
        await NamusKitCoreTesting.settle()
        draw()
    }

    /// Lays the root out and draws it, which is when SwiftUI runs what appears.
    private func draw() {
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
    }

    /// Takes the root out of its window, as a scene that closes does.
    func close() {
        window.contentView = nil
    }
}
#endif
