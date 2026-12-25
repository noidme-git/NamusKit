import NamusKitNostr
import NamusKitPlaces

extension AreaPostError {
    /// What a failure to make, sign or send a write means: a signer, store or task that can't go on now is unavailable,
    /// a signer that says no is unauthorized, and an answer that can't be trusted is malformed. The one reading of
    /// these failures in the kit, for the posts a service writes and the watches a registrar sends.
    ///
    /// - Parameter error: What a signer, the transport, or the kit's own code threw; an area post error stays itself.
    init(failure error: any Error) {
        self = switch error {
        case let error as AreaPostError: error
        case SignerError.refused: .unauthorized
        case SignerError.invalidAnswer, SignerError.malformed, is NostrError: .malformed
        default: .unavailable
        }
    }
}
