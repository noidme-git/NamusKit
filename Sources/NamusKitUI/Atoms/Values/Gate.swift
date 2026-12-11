/// Where content held back until someone may see it stands: hidden, asked for, or shown.
///
/// ```swift
/// GatedContent(state: request.state, reason: .request, message: Text("Photos show once Asha accepts")) { photos }
/// ```
public enum GateState: Sendable, Hashable, CaseIterable {
    /// Hidden, with a way forward where there is one.
    case locked
    /// Hidden, and asked for: the way forward was taken and waits on someone else.
    case requested
    /// Shown.
    case unlocked
}

/// Why content is held back: what the person would have to do, or wait for, to see it. The words are the app's; the
/// reason is the kit's, and the log writes it.
public enum GateReason: Sendable, Hashable, CaseIterable {
    /// It comes with a plan the person doesn't have, such as seeing who liked them.
    case plan
    /// It shows once another person accepts, such as contact details after a request is accepted.
    case acceptance
    /// It shows once the person asks for it and it's granted, such as private photos.
    case request
}
