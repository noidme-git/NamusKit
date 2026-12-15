import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitTesting
import Synchronization
import Testing
@testable import NamusKitRenderer

// Fixtures stay on one line each, so a case reads as the file it stands for.
// swiftlint:disable line_length

/// Random runs always end within their budget. Each case is a random program, a tap's list and the named lists it
/// runs, of writes, work outside the app that takes a random time, and waits on the person that take a random time,
/// run against a random budget of actions and time. The test plays the work and the person, moving the clock as each
/// takes its time, and checks that every wait for work ends by the time the run has left, that the run ends, that its
/// time on the clock less the person's stays within its limit, and that it ends as a plain model of the rules says:
/// the same writes, and one warning and the renderer's words exactly when its budget ended it.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RunBudgetPropertyTests {
    /// One step of a program.
    enum Step: CustomStringConvertible {
        /// A write: `screen.count` goes up by one.
        case write
        /// Work outside the app that takes `seconds` to answer, under the standard timeout of 5 seconds: its `then`
        /// writes once, its `catch` twice, and its `finally` once.
        case work(seconds: Int)
        /// A wait on the person that takes `seconds`: its `then` writes once, and its `finally` once.
        case person(seconds: Int)
        /// Runs the named list `list`.
        case run(list: Int)

        var description: String {
            switch self {
            case .write: "write"
            case .work(let seconds): "work(\(seconds))"
            case .person(let seconds): "person(\(seconds))"
            case .run(let list): "run(l\(list))"
            }
        }

        static let increment = #"{ "do": "state.set", "path": "screen.count", "value": { "=": "screen.count + 1" } }"#

        var json: String {
            switch self {
            case .write: Self.increment
            case .work(let seconds): #"{ "do": "work.run", "with": { "seconds": \#(seconds) }, "then": [ \#(Self.increment) ], "catch": [ \#(Self.increment), \#(Self.increment) ], "finally": [ \#(Self.increment) ] }"#
            case .person(let seconds): #"{ "do": "wait.person", "with": { "seconds": \#(seconds) }, "then": [ \#(Self.increment) ], "finally": [ \#(Self.increment) ] }"#
            case .run(let list): #"{ "do": "run", "actions": "l\#(list)" }"#
            }
        }
    }

    /// A random program and its budget. A named list runs only the lists after it, so no run loops.
    struct Program: CustomStringConvertible {
        static let listCount = 3
        static let capabilityTimeout = Duration.seconds(5)

        var tap: [Step]
        var lists: [[Step]]
        var actions: Int
        var time: Duration

        init(_ generator: inout SeededRandomNumberGenerator) {
            lists = (0..<Self.listCount).map { index in
                Self.steps(count: Int.random(in: 1...5, using: &generator), runningAfter: index, &generator)
            }
            tap = Self.steps(count: Int.random(in: 1...8, using: &generator), runningAfter: -1, &generator)
            actions = Int.random(in: 1...40, using: &generator)
            // Half a second past a whole one, so the run's time left never ties with a whole second of work.
            time = .milliseconds(Int.random(in: 1...20, using: &generator) * 1_000 + 500)
        }

        static func steps(count: Int, runningAfter list: Int, _ generator: inout SeededRandomNumberGenerator) -> [Step] {
            (0..<count).map { _ in
                switch Int.random(in: 0..<10, using: &generator) {
                case 0..<4: .write
                case 4..<7: .work(seconds: Int.random(in: 0...7, using: &generator))
                case 7: .person(seconds: [0, 30, 3_600].randomElement(using: &generator) ?? 0)
                default: list + 1 < listCount ? .run(list: Int.random(in: (list + 1)..<listCount, using: &generator)) : .write
                }
            }
        }

        var description: String {
            "\(actions) actions, \(time): tap \(tap), lists \(lists)"
        }

        var project: MiniProject {
            let lists = lists.enumerated().map { #""l\#($0.offset)": [ \#($0.element.map(\.json).joined(separator: ", ")) ]"# }
            return MiniProject.home(
                manifest: #""capabilities": ["work.run", "wait.person"]"#,
                extra: #""state": { "count": { "type": "integer", "initial": 0 } }, "actions": { \#(lists.joined(separator: ", ")) },"#,
                body: #"{ "type": "Button", "props": { "title": { "string": "home.title" } }, "on": { "tap": [ \#(tap.map(\.json).joined(separator: ", ")) ] } }"#
            )
        }
    }

    /// The rules of a run's budget as a plain model: how many writes a program makes, the time it takes outside the
    /// person's waits, and what ended it.
    struct Model {
        let program: Program
        var taken = 0
        var timeTaken = Duration.zero
        var spent: RunBudget.Spent?
        var writes = 0
        /// How its waits for work ended: answered, at the work's own timeout, or cut by the run's time.
        var work: [String: Int] = [:]

        init(_ program: Program) {
            self.program = program
            run(program.tap)
        }

        mutating func nextStep() -> Bool {
            guard spent == nil else { return false }
            guard timeTaken < program.time else {
                spent = .time(limit: program.time)
                return false
            }
            return true
        }

        mutating func takeAction() -> Bool {
            guard nextStep() else { return false }
            guard taken < program.actions else {
                spent = .actions(limit: program.actions)
                return false
            }
            taken += 1
            return true
        }

        mutating func run(_ steps: [Step]) {
            for step in steps {
                guard takeAction() else { return }
                switch step {
                case .write:
                    writes += 1
                case .run(let list):
                    run(program.lists[list])
                case .work(let seconds):
                    // The work answers in time, or its wait ends at its own timeout or the run's time left.
                    let limit = min(Program.capabilityTimeout, program.time - timeTaken)
                    let answers = Duration.seconds(seconds) < limit
                    timeTaken += answers ? .seconds(seconds) : limit
                    work[answers ? "answered" : limit == Program.capabilityTimeout ? "timedOut" : "cut", default: 0] += 1
                    guard nextStep() else { return }
                    run(answers ? [.write] : [.write, .write])
                    run([.write])
                case .person:
                    guard nextStep() else { return }
                    run([.write])
                    run([.write])
                }
            }
        }
    }

    /// The seconds a call's `with` asks it to take.
    nonisolated static func seconds(_ invocation: NamusKitLanguage.Capability.Invocation) -> Int {
        if case .integer(let seconds)? = invocation.arguments["seconds"] { seconds } else { 0 }
    }

    /// A run of `program`, held to its budget, whose capabilities make their calls through `calls`. Only the clock's
    /// tick sleeps on the clock yet, a long way off, so the only other sleep is a wait's timer.
    func start(_ program: Program, through calls: ProgramCalls) async throws -> TestRun {
        var limits = RendererLimits.standard
        limits.actionsPerRun = program.actions
        limits.timePerRun = program.time
        limits.capabilityTimeout = Program.capabilityTimeout
        limits.clockTick = .seconds(1_000_000)
        let parameters = [ParameterDeclaration("seconds", .integer)]
        let run = try await TestRun.start(program.project, allowing: ["work.run", "wait.person"], limits: limits, adding: { registry in
            registry.add(NamusKitLanguage.Capability("work.run", parameters: parameters, effects: [.storage]) { invocation in
                try await calls.call(.work(seconds: Self.seconds(invocation)))
            })
            registry.add(NamusKitLanguage.Capability("wait.person", parameters: parameters, effects: [.storage], timeout: .never) { invocation in
                try await calls.call(.person(seconds: Self.seconds(invocation)))
            })
        })
        await run.clock.waitForSleepers(count: 1)
        return run
    }

    /// Plays the work and the person of `run` until it ends: answers each call for work that takes less than its
    /// wait's limit once the clock has moved by that time, and lets the rest reach their limit; moves the clock by the
    /// time of each wait on the person. Returns the time the work took, and every wait whose limit outlived `time`,
    /// the run's.
    func play(_ calls: ProgramCalls, on run: TestRun, within time: Duration) async throws -> (Duration, [String]) {
        var problems: [String] = []
        var timeTaken = Duration.zero
        for await event in calls.events {
            switch event {
            case .work(let seconds):
                await run.clock.waitForSleepers(count: 2)
                let deadline = try #require(run.clock.nextDeadline)
                let limit = run.clock.now.duration(to: deadline)
                if timeTaken + limit > time { problems.append("a wait for work outlived the run's time: \(timeTaken) taken, \(limit) more") }
                if Duration.seconds(seconds) < limit {
                    run.clock.advance(by: .seconds(seconds))
                    timeTaken += .seconds(seconds)
                    calls.answer()
                } else {
                    run.clock.advance(to: deadline)
                    timeTaken += limit
                }
            case .person(let seconds):
                run.clock.advance(by: .seconds(seconds))
                calls.answer()
            case .ended:
                break
            }
        }
        return (timeTaken, problems)
    }

    /// Runs `program` to its end, playing its work and the person, and returns what went against the model.
    func check(_ program: Program, against model: Model) async throws -> [String] {
        let calls = ProgramCalls()
        let run = try await start(program, through: calls)
        let session = try await run.top()
        let button = try #require(try run.resolve([], in: session)).0
        let task = try #require(run.start("tap", on: button, in: session))
        let watcher = Task {
            await task.value
            calls.end()
        }
        defer { watcher.cancel() }
        var (timeTaken, problems) = try await play(calls, on: run, within: program.time)
        if timeTaken > program.time { problems.append("the run took \(timeTaken)") }
        if timeTaken != model.timeTaken { problems.append("the run took \(timeTaken), the model \(model.timeTaken)") }
        return problems + ended(run, session, as: model)
    }

    /// What went against the model in how the run ended: its writes, its warning and the renderer's words.
    func ended(_ run: TestRun, _ session: ScreenSession, as model: Model) -> [String] {
        var problems: [String] = []
        if session.store.value(of: "count") != .integer(model.writes) { problems.append("\(String(describing: session.store.value(of: "count"))) writes, the model \(model.writes)") }
        let warnings = run.entries("renderer.actions").filter { $0.level == .warning && $0.message.hasPrefix("Ended a run") }.map(\.message)
        let expected: [String] = switch model.spent {
        case .actions(let limit): ["Ended a run at actionsPerRun: it took the \(limit) actions one run may take"]
        case .time(let limit): ["Ended a run at timePerRun: it took the \(limit) one run may take"]
        case nil: []
        }
        if warnings != expected { problems.append("warned \(warnings), the model \(expected)") }
        if session.notice != (model.spent == nil ? nil : .failed) { problems.append("said \(String(describing: session.notice))") }
        return problems
    }

    /// 160 random programs end within their budgets, as the model says, and between them reach every ending: by
    /// their actions, by their time, and not at all, with work that answered, failed at its own timeout, and was cut
    /// by the run's time.
    @Test func randomRunsEndWithinTheirBudget() async throws {
        var generator = SeededRandomNumberGenerator(seed: 0x00B0_D6E7)
        var failures: [String] = []
        var endings: [String: Int] = [:]
        for index in 0..<160 {
            let program = Program(&generator)
            let model = Model(program)
            let problems = try await check(program, against: model)
            if !problems.isEmpty { failures.append("program \(index) (\(program)): \(problems)") }
            let ending = switch model.spent {
            case .actions: "actions"
            case .time: "time"
            case nil: "none"
            }
            endings[ending, default: 0] += 1
            endings.merge(model.work) { $0 + $1 }
        }
        #expect(failures.isEmpty, "\(failures.count) of 160: \(failures.prefix(3))")
        // Every ending was reached, so the programs tested each edge.
        for ending in ["actions", "time", "none", "answered", "timedOut", "cut"] {
            #expect(endings[ending, default: 0] > 0, "no program ended by \(ending): \(endings)")
        }
    }
}

/// The calls a random program's capabilities make, in the order they come: each says it came and how long it takes,
/// and waits until the test answers it, or it's cancelled.
final class ProgramCalls: Sendable {
    enum Event: Sendable {
        case work(seconds: Int)
        case person(seconds: Int)
        case ended
    }

    let events: AsyncStream<Event>
    private let sink: AsyncStream<Event>.Continuation
    private let held = Mutex<(lastID: UInt64, calls: [UInt64: CheckedContinuation<Value, any Error>])>((0, [:]))

    init() {
        (events, sink) = AsyncStream.makeStream()
    }

    func call(_ event: Event) async throws -> Value {
        let id = held.withLock { held in
            held.lastID += 1
            return held.lastID
        }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Value, any Error>) in
                let isCancelled = held.withLock { held -> Bool in
                    guard !Task.isCancelled else { return true }
                    held.calls[id] = continuation
                    return false
                }
                if isCancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    sink.yield(event)
                }
            }
        } onCancel: {
            held.withLock { $0.calls.removeValue(forKey: id) }?.resume(throwing: CancellationError())
        }
    }

    /// Answers every call held now.
    func answer() {
        let calls = held.withLock { held in
            defer { held.calls.removeAll() }
            return Array(held.calls.values)
        }
        for call in calls { call.resume(returning: .null) }
    }

    /// Says the run ended, and that no call comes after.
    func end() {
        sink.yield(.ended)
        sink.finish()
    }
}
