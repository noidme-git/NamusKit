import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// Who signs an area post: one signer for every post, or the one the app derives for the cell a post is filed in.
@Suite(.timeLimit(.minutes(1)))
struct AreaSigningTests {
    /// A derivation of one key for each cell, from the cell alone, as an app derives one from a person's own key.
    static let keyForEachCell: @Sendable (Geohash) async throws(SignerError) -> any NostrSigner = { cell in
        LocalSigner(PrivateKey(testSeed: cell.rawValue))
    }

    func scope(_ cell: String, lengths: ClosedRange<Int>) throws -> AreaScope {
        AreaScope(try #require(Geohash(rawValue: cell)), lengths: lengths)
    }

    @Test func oneSignerSignsEveryPost() async throws {
        let alice = PrivateKey(testSeed: "alice")
        let signing = AreaSigning.single(LocalSigner(alice))

        for scope in [try scope("u4pruy", lengths: 3...6), try scope("gcpvj0", lengths: 5...5)] {
            #expect(try await signing.signer(for: scope).publicKey == alice.publicKey)
        }
    }

    @Test func eachCellHasTheKeyTheAppDerivesForIt() async throws {
        let signing = AreaSigning.perCell(length: 5, signer: Self.keyForEachCell)

        let here = try await signing.signer(for: try scope("u4pruy", lengths: 3...6))
        let nextDoor = try await signing.signer(for: try scope("u4prvb", lengths: 3...6))

        #expect(here.publicKey == PrivateKey(testSeed: "u4pru").publicKey)
        #expect(nextDoor.publicKey == PrivateKey(testSeed: "u4prv").publicKey)
    }

    @Test func aScopeCoarserThanTheLengthIsSignedForItsFinestCell() async throws {
        let signing = AreaSigning.perCell(length: 6, signer: Self.keyForEachCell)

        let signer = try await signing.signer(for: try scope("u4pruy", lengths: 3...4))

        #expect(signer.publicKey == PrivateKey(testSeed: "u4pr").publicKey)
    }

    @Test func aScopeWithoutTheLengthsCellIsSignedForTheCellItsIn() async throws {
        let cells = try [#require(Geohash(rawValue: "u4p")), #require(Geohash(rawValue: "u4pruy"))]
        let scope = try #require(AreaScope(cells: cells))
        let signing = AreaSigning.perCell(length: 5, signer: Self.keyForEachCell)

        #expect(try await signing.signer(for: scope).publicKey == PrivateKey(testSeed: "u4pru").publicKey)
    }

    @Test(arguments: [SignerError.refused, .unavailable, .timedOut])
    func whatTheDerivationThrowsComesBack(error: SignerError) async throws {
        let signing = AreaSigning.perCell(length: 5) { _ throws(SignerError) -> any NostrSigner in throw error }

        await #expect(throws: error) { try await signing.signer(for: try scope("u4pruy", lengths: 3...6)) }
    }
}
