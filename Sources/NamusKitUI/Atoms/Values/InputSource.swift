/// Where a person's input to one of the kit's controls came from, as its log writes it: a button, a drag, a key, or
/// VoiceOver's adjust and named actions. A word the kit defines, never one the app passed in.
enum InputSource: Hashable, Sendable, CaseIterable {
    /// A tap on one of the control's buttons.
    case button
    /// A drag, such as a slider's thumb.
    case drag
    /// A key, such as an arrow key on a focused slider's thumb.
    case keyboard
    /// VoiceOver's swipe up or down, or one of its named actions.
    case accessibility
}
