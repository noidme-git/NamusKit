import Foundation
import Testing

/// NamusKitTrustUI writes no logs: it's pure value code that maps a trust assessment onto NamusKitUI's marks and
/// highlights, which docs/KITS.md keeps silent. The trust book logs what it asks and keeps, and the views that show the
/// marks log what people tap.
///
/// So the kit's coverage is this list: every public type, each with the reason it doesn't log, checked against the
/// sources, so a new type can't arrive without a decision. The kit's code ends at the molecules, so the list sits
/// with them.
struct LogCoverageTests {
    @Test("Every public type is listed as silent, with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        #expect(try PublicTypes.declared(inKit: "NamusKitTrustUI") == Set(LogCoverage.silentTypes.keys))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
    }
}

/// What this kit's logging covers: nothing logs, and each public type says why.
enum LogCoverage {
    /// The public types, which don't log, and why.
    static let silentTypes: [String: String] = [
        "TrustHighlight": "A value: the status a name shows from trust."
    ]
}
