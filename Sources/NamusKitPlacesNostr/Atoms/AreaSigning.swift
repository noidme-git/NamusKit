import NamusKitNostr
import NamusKitPlaces

/// Who signs a feed's area posts: one signer for every post, or one for each cell, which the app derives, so that posts
/// in different cells can't be linked by the key that signed them.
///
/// ```swift
/// let seller = AreaSigning.single(signer)                                  // a seller's listings, all theirs
/// let nearby = AreaSigning.perCell(length: 6) { cell in try await keys.signer(for: cell) }  // a key for each cell
/// ```
///
/// A post's author is the key that signs it. Under ``perCell(length:signer:)`` each cell's posts are by that cell's
/// key, which the app's `PersonKeys` maps to the person, or to no one, as it chooses.
public enum AreaSigning: Sendable {
    /// One signer for every post, such as the person's own, so their posts are known as theirs wherever they're filed.
    case single(any NostrSigner)

    /// A signer for each cell of `length`, which the app derives from the cell, such as from the person's own key and
    /// the cell's geohash, so posts in two cells aren't linked by their key.
    ///
    /// A post is signed by the signer of the cell its scope's finest cell is in at `length`, or of that finest cell
    /// when it's coarser. A `length` below 1 counts as 1.
    case perCell(length: Int, signer: @Sendable (Geohash) async throws(SignerError) -> any NostrSigner)

    /// The signer for a post filed under `scope`.
    ///
    /// - Throws: What the app's derivation throws, for a signer derived for each cell.
    public func signer(for scope: AreaScope) async throws(SignerError) -> any NostrSigner {
        switch self {
        case .single(let signer):
            return signer
        case .perCell(let length, let signer):
            return try await signer(Self.cell(of: scope, at: length))
        }
    }

    /// The cell a post filed under `scope` is signed for: under ``perCell(length:signer:)``, the one its signer is
    /// derived for; nil under ``single(_:)``, where no cell chooses the signer.
    func cell(for scope: AreaScope) -> Geohash? {
        switch self {
        case .single:
            nil
        case .perCell(let length, _):
            Self.cell(of: scope, at: length)
        }
    }

    /// The cell `scope`'s finest cell is in at `length`, or that finest cell when it's coarser; a `length` below 1
    /// counts as 1.
    private static func cell(of scope: AreaScope, at length: Int) -> Geohash {
        let length = min(max(length, 1), scope.cell.length)
        return scope.cell.chain(lengths: length...length).first ?? scope.cell
    }
}
