/// What a file of a project's folder is (spec 8.3).
enum FileRole: Equatable, Sendable {
    /// `app.nms` at the top of the folder: the manifest.
    case manifest
    /// A source file the check reads: a `.nms` file outside the resource folders.
    case source
    /// A resource file in the 0.1 format: a theme, the settings file, the catalog, bundled content or a fixture.
    case resource
    /// A file a project never holds (N0202). It is never read.
    case unexpected
    /// A hidden file, or a file in a hidden folder: no part of the project.
    case hidden
}
