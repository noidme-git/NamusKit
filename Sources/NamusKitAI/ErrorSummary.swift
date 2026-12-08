import Foundation

/// What identifies an error in a log line, without the description or payload that can carry people's words.
///
/// A Swift error is named by its type, without its module, and its case:
/// `LanguageModelSession.GenerationError.refusal`. An error from Foundation or Objective-C, or one a framework passes
/// on as an `NSError`, is named by its domain and code, followed by those of the errors beneath it:
/// `NSURLErrorDomain -1001 ← NSPOSIXErrorDomain 60`.
enum ErrorSummary {
    /// How many errors deep a summary follows the chain of underlying errors.
    static let maximumDepth = 4

    /// The summary of `error`.
    static func text(for error: any Error) -> String {
        let nsError = error as NSError
        // A Swift error that doesn't name its own domain bridges with its type's name as the domain, and a code made up
        // by the bridge: its type and case say more.
        let isSwiftError = nsError.domain == String(reflecting: type(of: error))
        var parts = [isSwiftError ? swiftName(of: error) : "\(nsError.domain) \(nsError.code)"]
        var underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
        while let next = underlying, parts.count < maximumDepth {
            parts.append("\(next.domain) \(next.code)")
            underlying = next.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return parts.joined(separator: " ← ")
    }

    /// An enum's type and case, or the type alone for anything else, and for a case that could be named only by its
    /// type's own description.
    private static func swiftName(of error: any Error) -> String {
        let errorType = type(of: error)
        let typeName = withoutModule(String(reflecting: errorType))
        let mirror = Mirror(reflecting: error)
        guard mirror.displayStyle == .enum else {
            return typeName
        }
        // A case with a payload reflects as one child named after the case; the payload itself is left out.
        if let caseName = mirror.children.first?.label {
            return "\(typeName).\(caseName)"
        }
        // A case without a payload prints as its name, unless its type prints itself another way, which could say
        // anything. The type is asked, not the value: any error converts to an NSError, which describes itself.
        let printsItself = errorType is any TextOutputStreamable.Type
            || errorType is any CustomStringConvertible.Type
            || errorType is any CustomDebugStringConvertible.Type
        return printsItself ? typeName : "\(typeName).\(String(describing: error))"
    }

    /// `name` without the module it starts with.
    private static func withoutModule(_ name: String) -> String {
        guard let dot = name.firstIndex(of: ".") else {
            return name
        }
        return String(name[name.index(after: dot)...])
    }
}
