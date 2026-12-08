import Foundation
import NamusKitAPI

/// A sample API resource.
struct Profile: Codable, Equatable, Sendable {
    var id: String
    var name: String
}

extension Endpoint where Response == Profile {
    /// A sample endpoint, made the way an app makes its own.
    static func profile(id: String) -> Endpoint {
        Endpoint(path: "profiles/\(id)")
    }
}

/// An error a test throws on purpose.
struct PlannedFailure: Error, Equatable {}

extension Data {
    /// The bytes in lowercase hexadecimal.
    var hex: String {
        map { String(format: "%02x", $0) }.joined()
    }
}

/// The status code of `response`, which a stub server always gives as an HTTP answer.
func statusCode(of response: URLResponse) -> Int? {
    (response as? HTTPURLResponse)?.statusCode
}

/// The `URLError` code `body` fails with, or nil when it fails otherwise or not at all.
func urlErrorCode(_ body: () async throws -> Void) async -> URLError.Code? {
    do {
        try await body()
        return nil
    } catch let error as URLError {
        return error.code
    } catch {
        return nil
    }
}
