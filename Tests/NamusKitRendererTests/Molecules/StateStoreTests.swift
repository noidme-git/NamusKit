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
        let saved = try #require(kept.load(PersistedState.key(forApp: first.runtime.app.manifest.id)))
        #expect(String(decoding: saved, as: UTF8.self) == #"{"count":4}"#)

        let second = try await TestRun.start(Self.project, keptState: kept)
        #expect(second.runtime.appState.value(of: "count") == .integer(4))
        #expect(second.runtime.appState.value(of: "code") == .string(""))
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
