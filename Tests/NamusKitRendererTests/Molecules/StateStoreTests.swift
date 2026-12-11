import Foundation
import NamusKitCore
import NamusKitLanguage
import Testing
@testable import NamusKitRenderer

/// State holds only what its declaration allows: its type, its range and its length. A write that doesn't fit is
/// refused and the state keeps its value; app state declared `persist` is kept, and dropped when it no longer fits.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct StateStoreTests {
    static let project = MiniProject.home(
        manifest: #"""
        "state": {
          "count": { "type": "integer", "initial": 1, "range": [0, 5], "persist": true },
          "code": { "type": "string", "initial": "", "maxLength": 4, "sensitive": true }
        }
        """#,
        extra: #""state": { "flag": { "type": "bool", "initial": false } },"#,
        body: #"{ "type": "Text", "props": { "text": { "string": "home.title" } } }"#
    )

    @Test func aWriteThatFitsIsKept() async throws {
        let run = try await TestRun.start(Self.project)
        let store = run.runtime.appState
        #expect(store.set(.integer(3), at: "count").isSuccess)
        #expect(store.value(of: "count") == .integer(3))
        #expect(run.entries("renderer.state").map(\.message) == ["Set app.count"])
    }

    @Test func aWriteThatDoesntFitIsRefusedAndTheValueStays() async throws {
        let run = try await TestRun.start(Self.project)
        let store = run.runtime.appState
        #expect(store.set(.string("3"), at: "count") == .failure(.type))
        #expect(store.set(.integer(9), at: "count") == .failure(.range))
        #expect(store.set(.string("12345"), at: "code") == .failure(.length))
        #expect(store.set(.integer(1), at: "missing") == .failure(.undeclared))
        #expect(store.value(of: "count") == .integer(1))
        #expect(store.value(of: "code") == .string(""))
        #expect(run.entries("renderer.state").map(\.level) == [.warning, .warning, .warning, .warning])
    }

    @Test func aResetGoesBackToTheInitialValue() async throws {
        let run = try await TestRun.start(Self.project)
        let session = try await run.top()
        #expect(session.store.set(.bool(true), at: "flag").isSuccess)
        session.store.reset("flag")
        #expect(session.store.value(of: "flag") == .bool(false))
    }

    @Test func persistedAppStateIsKeptAcrossRunsAndNothingElseIs() async throws {
        let kept = InMemoryKeyValueStore()
        let first = try await TestRun.start(Self.project, keptState: kept)
        first.runtime.appState.set(.integer(4), at: "count")
        first.runtime.appState.set(.string("1234"), at: "code")
        first.runtime.stop()
        let saved = try #require(kept.load(PersistedState.key(forApp: first.runtime.app.manifest.id)))
        #expect(String(decoding: saved, as: UTF8.self) == #"{"count":4}"#)

        let second = try await TestRun.start(Self.project, keptState: kept)
        #expect(second.runtime.appState.value(of: "count") == .integer(4))
        #expect(second.runtime.appState.value(of: "code") == .string(""))
    }

    /// Typing into a kept field: the writes wait out the delay and are saved once, with the last value.
    @Test func aRunOfWritesIsSavedOnceAfterTheDelay() async throws {
        let kept = InMemoryKeyValueStore()
        let run = try await TestRun.start(Self.project, keptState: kept)
        let store = run.runtime.appState
        let key = PersistedState.key(forApp: run.runtime.app.manifest.id)
        for count in 2...4 { store.set(.integer(count), at: "count") }
        let pending = try #require(store.pendingSave)
        run.clock.advance(by: RendererLimits.standard.keptStateDelay - .milliseconds(1))
        #expect(kept.load(key) == nil)
        run.clock.advance(by: .milliseconds(1))
        await pending.value
        #expect(kept.load(key).map { String(decoding: $0, as: UTF8.self) } == #"{"count":4}"#)
        #expect(store.pendingSave == nil)
        #expect(run.entries("renderer.state").filter { $0.message.hasPrefix("Kept ") }.map(\.message) == [
            "Kept 1 value(s) of app state: 11 bytes"
        ])
    }

    /// Saving is throttled, not put off while writes go on: a write 0.9 seconds after the first joins the save the
    /// first started, which lands one delay after the first write, holding both, not one delay after the last.
    @Test func keptStateIsSavedOneDelayAfterTheFirstWriteHoweverTheWritesGoOn() async throws {
        let kept = InMemoryKeyValueStore()
        let run = try await TestRun.start(Self.project, keptState: kept)
        let store = run.runtime.appState
        let key = PersistedState.key(forApp: run.runtime.app.manifest.id)
        store.set(.integer(2), at: "count")
        let pending = try #require(store.pendingSave)
        run.clock.advance(by: .milliseconds(900))
        store.set(.integer(3), at: "count")
        #expect(store.pendingSave == pending)
        run.clock.advance(by: .milliseconds(100))
        await pending.value
        #expect(kept.load(key).map { String(decoding: $0, as: UTF8.self) } == #"{"count":3}"#)
        #expect(store.pendingSave == nil)
    }

    /// A closed store, as its run ended, drops the save waiting and keeps no later write; its values stay in memory.
    @Test func aClosedStoreKeepsNothingMore() async throws {
        let kept = InMemoryKeyValueStore()
        let run = try await TestRun.start(Self.project, keptState: kept)
        let store = run.runtime.appState
        store.set(.integer(2), at: "count")
        store.close()
        #expect(store.pendingSave == nil)
        store.set(.integer(3), at: "count")
        store.saveKept()
        run.clock.advance(by: RendererLimits.standard.keptStateDelay * 2)
        #expect(store.pendingSave == nil)
        #expect(kept.load(PersistedState.key(forApp: run.runtime.app.manifest.id)) == nil)
        #expect(store.value(of: "count") == .integer(3))
    }

    /// Kept state that would save past the byte limit isn't written: what was kept before stays, and it's logged.
    @Test func aSavePastTheByteLimitIsRefusedAndLogged() async throws {
        let kept = InMemoryKeyValueStore()
        var limits = RendererLimits.standard
        limits.keptStateBytes = 8
        let run = try await TestRun.start(Self.project, keptState: kept, limits: limits)
        run.runtime.appState.set(.integer(4), at: "count")
        run.runtime.stop()
        #expect(kept.load(PersistedState.key(forApp: run.runtime.app.manifest.id)) == nil)
        #expect(run.entries("renderer.state").contains {
            $0.level == .error && $0.message == "Couldn't keep app state: 11 bytes, past the limit of 8"
        })
    }

    /// Text is measured in Unicode scalars: a letter with a hundred combining marks is a hundred and one, not one.
    @Test func textIsMeasuredInUnicodeScalars() async throws {
        let run = try await TestRun.start(Self.project)
        let store = run.runtime.appState
        let marked = "a" + String(repeating: "\u{301}", count: 100)
        #expect(marked.count == 1)
        #expect(store.set(.string(marked), at: "code") == .failure(.length))
        #expect(store.set(.string("a\u{301}b\u{301}"), at: "code").isSuccess)
    }

    @Test func aKeptValueThatNoLongerFitsIsDropped() async throws {
        let kept = InMemoryKeyValueStore()
        let probe = try await TestRun.start(Self.project)
        kept.save(Data(#"{"count":99}"#.utf8), to: PersistedState.key(forApp: probe.runtime.app.manifest.id))
        let run = try await TestRun.start(Self.project, keptState: kept)
        #expect(run.runtime.appState.value(of: "count") == .integer(1))
        #expect(run.entries("renderer.state").contains {
            $0.level == .warning && $0.message == "Dropped 1 kept value(s) that no longer fit their declaration"
        })
    }

    @Test func screenStateEndsWithItsScreen() async throws {
        let run = try await TestRun.start(Self.project.with(
            "screens/next.namus.json",
            MiniProject.screen("next", body: #"{ "type": "Spacer" }"#)
        ))
        let next = ScreenInstance(screen: "next")
        #expect(run.runtime.navigation.push(next))
        let session = try #require(run.runtime.prepare(next))
        #expect(run.runtime.navigation.back())
        run.runtime.releaseSessions()
        #expect(run.runtime.existingSession(for: next) == nil)
        #expect(session.isStopped)
        #expect(run.runtime.prepare(next) !== session)
    }
}

extension Result where Success == Void, Failure == StateRejection {
    static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.success, .success): true
        case (.failure(let left), .failure(let right)): left == right
        default: false
        }
    }
}
