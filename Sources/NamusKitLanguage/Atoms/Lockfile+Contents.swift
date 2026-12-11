extension Lockfile {
    /// A lockfile as read: the SHA-256 of every file the build checked, so an app runs exactly those files.
    ///
    /// It holds no dates, machine names or tool versions, so two builds of the same files write the same bytes. Which
    /// renderer can run the files is the manifest's `minimumRenderer`, checked when the app loads.
    public struct Contents: Hashable, Sendable {
        /// The format the lockfile is written in.
        public let version: FormatVersion
        /// Each file's hash, `sha256-` and 43 characters of base64url, by its path in the project.
        public let files: [String: String]
    }
}
