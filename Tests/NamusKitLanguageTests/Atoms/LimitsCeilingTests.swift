import Foundation
import Testing
@testable import NamusKitLanguage

/// Every bound in ``Limits`` can be lowered and never raised: its standard value is the language version's ceiling.
///
/// Each bound has one entry in ``counts`` or is ``Limits/remoteSettingsLifetime``, so a bound added to ``Limits``
/// without an entry fails ``everyBoundIsListed()``.
@Suite struct LimitsCeilingTests {
    /// The bounds that count, by name.
    static let counts: [String: WritableKeyPath<Limits, Int> & Sendable] = [
        "fileBytes": \.fileBytes, "projectBytes": \.projectBytes, "files": \.files, "jsonDepth": \.jsonDepth,
        "nodesPerScreen": \.nodesPerScreen, "nodesPerApp": \.nodesPerApp, "children": \.children,
        "fragmentDepth": \.fragmentDepth, "formulaLength": \.formulaLength, "formulaNodes": \.formulaNodes,
        "formulaDepth": \.formulaDepth, "formulaSteps": \.formulaSteps, "literalLength": \.literalLength,
        "screenState": \.screenState, "appState": \.appState, "stateStringLength": \.stateStringLength,
        "declaredStringLength": \.declaredStringLength, "actionsPerList": \.actionsPerList,
        "actionDepth": \.actionDepth, "screens": \.screens, "backends": \.backends, "endpoints": \.endpoints,
        "imageHosts": \.imageHosts, "links": \.links, "deepLinks": \.deepLinks, "responseBytes": \.responseBytes,
        "declaredResponseBytes": \.declaredResponseBytes, "itemsPerPage": \.itemsPerPage,
        "itemsPerList": \.itemsPerList, "remoteSettingsBytes": \.remoteSettingsBytes,
        "remoteSettingsKeys": \.remoteSettingsKeys,
        "contentStringLength": \.contentStringLength, "stringCatalogBytes": \.stringCatalogBytes,
        "contentIdentifierLength": \.contentIdentifierLength
    ]

    @Test func everyBoundIsListed() {
        let declared = Set(Mirror(reflecting: Limits.standard).children.compactMap(\.label))
        #expect(declared == Set(Self.counts.keys).union(["remoteSettingsLifetime"]))
    }

    /// A bound lowered holds what it's given, down to nothing, and goes back up as far as its ceiling.
    @Test(arguments: counts.keys.sorted())
    func aBoundCanBeLoweredAndSetBackToItsCeiling(_ name: String) throws {
        let bound = try #require(Self.counts[name])
        let ceiling = Limits.standard[keyPath: bound]
        var limits = Limits.standard
        for value in [ceiling - 1, 1, 0, ceiling] {
            limits[keyPath: bound] = value
            #expect(limits[keyPath: bound] == value)
        }
        #expect(limits == Limits.standard)
    }

    @Test func theRemoteSettingsLifetimeCanBeLoweredAndSetBackToItsCeiling() {
        var limits = Limits.standard
        limits.remoteSettingsLifetime = .seconds(60)
        #expect(limits.remoteSettingsLifetime == .seconds(60))
        limits.remoteSettingsLifetime = Limits.standard.remoteSettingsLifetime
        #expect(limits == Limits.standard)
    }

    #if os(macOS)
    /// An app, a tool or a test that sets a bound past the language version's ceiling stops, so no build can loosen
    /// a bound.
    @Test(arguments: counts.keys.sorted())
    func raisingABoundPastItsCeilingStopsTheProgram(_ name: String) async {
        await #expect(processExitsWith: .failure) { [name] in
            guard let bound = LimitsCeilingTests.counts[name] else { return }
            var limits = Limits.standard
            limits[keyPath: bound] = Limits.standard[keyPath: bound] + 1
        }
    }

    @Test func raisingTheRemoteSettingsLifetimeStopsTheProgram() async {
        await #expect(processExitsWith: .failure) {
            var limits = Limits.standard
            limits.remoteSettingsLifetime += .seconds(1)
        }
    }
    #endif
}
