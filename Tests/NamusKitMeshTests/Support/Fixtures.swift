import Foundation
@testable import NamusKitMesh

/// The date every test clock and simulation starts at: a whole number of seconds, so dates worked out from it are
/// exact.
let testStartDate = Date(timeIntervalSince1970: 1_800_000_000)

extension Mesh.Policy {
    /// The standard policy, but with relays at once, for tests that await results rather than move a clock.
    static var immediateRelays: Mesh.Policy {
        var policy = Mesh.Policy.standard
        policy.relayDelay = .zero ... .zero
        return policy
    }
}

extension Data {
    /// `count` bytes that differ from one position to the next, so a misplaced fragment shows.
    static func pattern(count: Int) -> Data {
        Data((0 ..< count).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ 7) })
    }
}

extension Mesh.LinkID {
    /// A new random link ID.
    static func random() -> Mesh.LinkID {
        Mesh.LinkID(UUID())
    }
}
