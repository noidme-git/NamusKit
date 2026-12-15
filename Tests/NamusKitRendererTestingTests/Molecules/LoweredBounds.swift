import Foundation
import NamusKitLanguage
import NamusKitRendererTesting

/// The most an example takes of each of the language's bounds on what a definition says, as the checker counts it:
/// the bound lowered on a copy, as an app may, to the least value the checker still accepts the example at.
///
/// The checker is the one owner of these counts, so nothing here counts again: a bound the example needs `n` of passes
/// at `n` and is refused at `n - 1`, and since a bound that passes passes at every higher value too, a binary search
/// finds `n` in a few checks.
enum LoweredBounds {
    /// Why an example couldn't be measured.
    enum Failure: Error {
        /// The checker refuses the example at the standard limits, so lowering them measures nothing.
        case refusedAtTheStandardLimits([Diagnostic])
    }

    /// The bounds lowered, by name.
    static let bounds: [String: WritableKeyPath<Limits, Int> & Sendable] = [
        "formulaNodes": \.formulaNodes,
        "formulaDepth": \.formulaDepth,
        "nodesPerScreen": \.nodesPerScreen,
        "nodesPerApp": \.nodesPerApp,
        "children": \.children,
        "fragmentDepth": \.fragmentDepth,
        "jsonDepth": \.jsonDepth,
        "actionsPerList": \.actionsPerList,
        "actionDepth": \.actionDepth
    ]

    /// The least value of each bound the checker accepts the example `name` at, its files read from its folder as a
    /// tool reads them, in a debug build, with its lock left unchecked.
    static func measure(_ name: String) throws -> [String: Int] {
        let vocabulary = try ExampleRegistrations.vocabulary()
        let folder = ExampleProjects.folder(name)
        func check(_ limits: Limits) -> ValidationReport {
            ProjectCheck(vocabulary: vocabulary, limits: limits, configuration: .debug)
                .validate(projectAt: folder, checksLock: false)
        }
        let standard = check(.standard)
        guard standard.isValid else { throw Failure.refusedAtTheStandardLimits(standard.errors) }
        return bounds.mapValues { bound in least(bound) { check($0).isValid } }
    }

    /// The least value of `bound` at which `passes` holds, between 0 and the bound's standard value, for a `passes`
    /// that holds at the standard value and, once it holds, at every value above.
    static func least(_ bound: WritableKeyPath<Limits, Int>, passing passes: (Limits) -> Bool) -> Int {
        var low = 0
        var high = Limits.standard[keyPath: bound]
        while low < high {
            let middle = (low + high) / 2
            var limits = Limits.standard
            limits[keyPath: bound] = middle
            if passes(limits) {
                high = middle
            } else {
                low = middle + 1
            }
        }
        return low
    }
}
