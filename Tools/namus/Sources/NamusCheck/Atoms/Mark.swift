/// The mark a type spec gives a value (spec 8.6): whether it may hold personal data.
package enum Mark: Hashable, Sendable {
    /// `plain`: the value holds no personal data.
    case plain
    /// `sensitive`: the value may hold personal data.
    case sensitive
}
