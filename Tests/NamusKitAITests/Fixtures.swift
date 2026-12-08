import FoundationModels
import NamusKitAI
import NamusKitCore
import Synchronization

// Types the tests share: a structured response, tools for the scripted model to call, and errors.

/// A structured response: a day's forecast for a city.
@Generable
struct Forecast: Equatable {
    @Guide(description: "The city")
    var city: String
    @Guide(description: "The day's high, in degrees Celsius")
    var high: Int
}

/// A tool that answers with the weather in a city.
struct WeatherTool: Tool {
    let name = "weather"
    let description = "Gets today's weather for a city."

    @Generable
    struct Arguments {
        @Guide(description: "The city")
        var city: String
    }

    func call(arguments: Arguments) async throws -> String {
        "Sunny in \(arguments.city)"
    }
}

/// A tool that answers with a structured forecast.
struct ForecastTool: Tool {
    let name = "forecast"
    let description = "Gets the forecast for a city."

    @Generable
    struct Arguments {
        @Guide(description: "The city")
        var city: String
    }

    func call(arguments: Arguments) async throws -> Forecast {
        Forecast(city: arguments.city, high: 31)
    }
}

/// A tool that always fails.
struct CalendarTool: Tool {
    let name = "calendar"
    let description = "Reads the calendar for a day."

    @Generable
    struct Arguments {
        @Guide(description: "The day")
        var day: String
    }

    func call(arguments: Arguments) async throws -> String {
        throw FixtureError.offline
    }
}

/// A tool that answers, but cancels the task of the request it runs in.
struct CancellingTool: Tool {
    let name = "interrupt"
    let description = "Stops the request it runs in."

    @Generable
    struct Arguments {
        @Guide(description: "Anything")
        var note: String
    }

    func call(arguments: Arguments) async throws -> String {
        withUnsafeCurrentTask { $0?.cancel() }
        return "done"
    }
}

/// An error that isn't the kit's or the framework's.
enum FixtureError: Error {
    case offline
}

/// An error whose description carries text, as a framework's might.
enum DescribedError: Error, CustomStringConvertible {
    case leaked

    var description: String {
        "secret words"
    }
}

/// An error that writes its own text when printed, as a framework's might.
enum StreamedError: Error, TextOutputStreamable {
    case leaked

    func write<Target: TextOutputStream>(to target: inout Target) {
        target.write("secret words")
    }
}

/// A log sink that keeps every entry it's given.
final class RecordingLogSink: LogSink {
    private let recorded = Mutex<[LogEntry]>([])

    /// The entries recorded, oldest first.
    var entries: [LogEntry] {
        recorded.withLock { $0 }
    }

    func record(_ entry: LogEntry) {
        recorded.withLock { $0.append(entry) }
    }
}

/// Response options at the ends of their ranges, and just outside them.
enum OptionSamples {
    /// Options at the ends of their ranges, which every session accepts.
    static let inRange: [ResponseOptions] = [
        ResponseOptions(),
        ResponseOptions(sampling: .greedy),
        ResponseOptions(temperature: 0),
        ResponseOptions(temperature: 10),
        ResponseOptions(maximumTokens: 1),
        ResponseOptions(sampling: .random(top: 1)),
        ResponseOptions(sampling: .random(probabilityThreshold: 0)),
        ResponseOptions(sampling: .random(probabilityThreshold: 1))
    ]

    /// Options just outside their ranges, which the framework would refuse or quietly change.
    static let outOfRange: [ResponseOptions] = [
        ResponseOptions(temperature: -0.1),
        ResponseOptions(temperature: .infinity),
        ResponseOptions(maximumTokens: 0),
        ResponseOptions(maximumTokens: -1),
        ResponseOptions(sampling: .random(top: 0)),
        ResponseOptions(sampling: .random(probabilityThreshold: -0.1)),
        ResponseOptions(sampling: .random(probabilityThreshold: 1.01))
    ]

    /// Options that aren't numbers. The framework can't encode them, and stops the process when asked with one.
    static let notANumber: [ResponseOptions] = [
        ResponseOptions(temperature: .nan),
        ResponseOptions(sampling: .random(probabilityThreshold: .nan))
    ]
}

/// A count that tasks can add to.
final class Counter: Sendable {
    private let count = Mutex(0)

    /// The count so far.
    var value: Int {
        count.withLock { $0 }
    }

    func increment() {
        count.withLock { $0 += 1 }
    }
}

/// A flag one task raises and another checks.
final class Flag: Sendable {
    private let raised = Mutex(false)

    /// Whether the flag is up.
    var isRaised: Bool {
        raised.withLock { $0 }
    }

    func raise() {
        raised.withLock { $0 = true }
    }
}

/// Returns once the calling task is cancelled.
func waitUntilCancelled() async {
    let (never, continuation) = AsyncStream<Never>.makeStream()
    for await _ in never {}
    withExtendedLifetime(continuation) {}
}
