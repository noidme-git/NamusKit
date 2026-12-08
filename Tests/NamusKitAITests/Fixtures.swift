import FoundationModels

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
