/// What went wrong reading or publishing area posts, whatever backend carries them: its adapter maps its own failures
/// onto these cases, and logs its own transport's details.
///
/// A log writes it by its case alone, such as `AreaPostError.invalid`: never the field a backend named, nor the wait
/// it asked for, which are the backend's words.
public enum AreaPostError: Error, Sendable, Hashable {
    /// The backend refused the post as malformed, and names the field it refused when it does, in its own words.
    case invalid(field: String?)
    /// The backend refused the post by its own rules, such as what it lets be posted: trying again won't help.
    case refused
    /// The author has reached a limit the backend sets, such as how many posts they may keep at once.
    case limitReached
    /// The backend asks to wait before trying again, for `retryAfter` when it says.
    case rateLimited(retryAfter: Duration?)
    /// The backend wants the author to prove who they are first, or doesn't accept them.
    case unauthorized
    /// No backend could be reached, or none could do it now.
    case unavailable
    /// The backend has withdrawn the posts, so it serves none of what it withdrew, but copies of them elsewhere, such
    /// as on a mirror, may take the withdrawal only later. What follows a withdrawal can go ahead; send the same key
    /// again later, and the withdrawal reaches those copies.
    case copiesPending
    /// The post is larger than the backend takes.
    case tooLarge
    /// The backend doesn't do this, or not for this post, such as withdrawing an ephemeral one.
    case unsupported
    /// What came back couldn't be read, or broke the kit's limits.
    case malformed
}
