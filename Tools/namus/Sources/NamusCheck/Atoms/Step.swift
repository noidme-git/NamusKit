/// The step of a check that finds a diagnostic (spec 8.1). Which step finds an error decides whether it counts:
/// lowering is defined only for a project that passes the first three steps, so the IR's rules are applied only
/// when no file has an error of those.
enum Step: Sendable {
    /// Steps 1 to 3: reading and parsing the files, resolving names, and the rules of 8.3 to 8.11.
    case source
    /// Step 5: the rules of the IR that a source can break, with spans in the source (8.12).
    case intermediateRepresentation
}
