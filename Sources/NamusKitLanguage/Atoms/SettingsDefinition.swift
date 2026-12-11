import NamusKitIdentity

/// The settings file, `settings.namus.json`: typed values with bundled defaults, some of which a signed payload from
/// a declared endpoint may change within their bounds.
///
/// Settings are values, never behaviour: a remote value can change a limit or choose among declared choices, but it
/// can never make a screen or a capability reachable that the defaults leave unreachable, and nothing remote writes a
/// person's own choices.
public struct SettingsDefinition: Hashable, Sendable {
    /// The type of a setting.
    public enum Kind: String, Hashable, Sendable, CaseIterable {
        /// `true` or `false`.
        case bool
        /// A whole number.
        case integer
        /// A double.
        case number
        /// Text.
        case string
        /// A length of time.
        case duration
        /// A moment.
        case date

        /// The value type formulas read the setting as.
        public var valueType: ValueType {
            switch self {
            case .bool: .bool
            case .integer: .integer
            case .number: .number
            case .string: .string
            case .duration: .duration
            case .date: .date
            }
        }
    }

    /// One setting.
    public struct Setting: Hashable, Sendable {
        /// Its type.
        public let kind: Kind
        /// Its bundled value.
        public let defaultValue: Literal
        /// The lowest and highest number it may be; nil for no bounds.
        public let range: ClosedRange<Double>?
        /// The values a string setting may take; empty for any.
        public let choices: [Identifier]
        /// The most characters a string setting may hold; nil for the standard limit.
        public let maximumLength: Int?
        /// Whether a signed remote payload may change it.
        public let isRemote: Bool
    }

    /// Where remote values come from, and the key that signs them.
    public struct Remote: Hashable, Sendable {
        /// The endpoint, as `<data file>.<endpoint>`: a GET.
        public let endpoint: QualifiedName
        /// The Ed25519 public key that signs payloads, written in the file as 43 characters of base64url.
        public let signedBy: VerifyingKey
        /// How often the values are fetched again.
        public let refresh: Duration
    }

    /// The format the settings are written in.
    public let version: FormatVersion
    /// The settings file's identifier.
    public let id: Identifier
    /// The settings, by key; formulas read them as `settings.<key>`.
    public let values: [Identifier: Setting]
    /// Where remote values come from; nil when none may.
    public let remote: Remote?
}

/// The lock, `namus.lock.json`: the SHA-256 of every file the build checked, so an app runs exactly those files.
///
/// It holds no dates and no machine names, so two builds of the same files write the same bytes.
public struct LockFile: Hashable, Sendable {
    /// The format the lock is written in.
    public let version: FormatVersion
    /// The version of the renderer the files were checked for, `major.minor.patch`.
    public let renderer: String
    /// Each file's hash, `sha256-` and 43 characters of base64url, by its path in the project.
    public let files: [String: String]
}

/// One file of a project, as read.
public enum Definition: Hashable, Sendable {
    /// The app manifest.
    case app(AppManifest)
    /// A screen.
    case screen(ScreenDefinition)
    /// A fragment.
    case fragment(FragmentDefinition)
    /// A theme.
    case theme(ThemeDefinition)
    /// A data file.
    case data(DataDefinition)
    /// The settings.
    case settings(SettingsDefinition)
    /// The lock.
    case lock(LockFile)

    /// The `kind` the file is written with.
    public var kind: String {
        switch self {
        case .app: "app"
        case .screen: "screen"
        case .fragment: "fragment"
        case .theme: "theme"
        case .data: "data"
        case .settings: "settings"
        case .lock: "lock"
        }
    }
}
