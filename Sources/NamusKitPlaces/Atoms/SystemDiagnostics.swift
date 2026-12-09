/// What the system says about why locations don't come or a region isn't watched, as flags on each of its location
/// updates and region events, so the services can log and act on them without Core Location at hand.
struct SystemDiagnostics: OptionSet, Sendable, Hashable {
    let rawValue: Int

    /// The person doesn't let the app have their location.
    static let authorizationDenied = SystemDiagnostics(rawValue: 1 << 0)
    /// Location Services are off for the whole device.
    static let authorizationDeniedGlobally = SystemDiagnostics(rawValue: 1 << 1)
    /// The person can't let the app have their location, such as under parental controls.
    static let authorizationRestricted = SystemDiagnostics(rawValue: 1 << 2)
    /// The system is asking the person now.
    static let authorizationRequestInProgress = SystemDiagnostics(rawValue: 1 << 3)
    /// The app isn't in use and has no session that lets it go on in the background.
    static let insufficientlyInUse = SystemDiagnostics(rawValue: 1 << 4)
    /// The app needs a service session for what it asked.
    static let serviceSessionRequired = SystemDiagnostics(rawValue: 1 << 5)
    /// Precise Location is off.
    static let accuracyLimited = SystemDiagnostics(rawValue: 1 << 6)
    /// The device can't tell where it is for now.
    static let locationUnavailable = SystemDiagnostics(rawValue: 1 << 7)
    /// The device is still, so updates pause until it moves.
    static let stationary = SystemDiagnostics(rawValue: 1 << 8)
    /// The app watches more regions than the system allows.
    static let conditionLimitExceeded = SystemDiagnostics(rawValue: 1 << 9)
    /// The device can't watch this kind of region.
    static let conditionUnsupported = SystemDiagnostics(rawValue: 1 << 10)
    /// The system can't keep the region across launches now.
    static let persistenceUnavailable = SystemDiagnostics(rawValue: 1 << 11)

    /// The flags under which no location comes.
    static let blockingUpdates: SystemDiagnostics = [
        .authorizationDenied, .authorizationDeniedGlobally, .authorizationRestricted, .insufficientlyInUse,
        .serviceSessionRequired, .locationUnavailable
    ]

    /// The flags under which the system can't watch a region, or can't watch it as asked.
    static let blockingRegions: SystemDiagnostics = [
        .authorizationDenied, .authorizationDeniedGlobally, .authorizationRestricted, .insufficientlyInUse,
        .serviceSessionRequired, .accuracyLimited, .conditionLimitExceeded, .conditionUnsupported,
        .persistenceUnavailable
    ]

    /// A flag as logs write it.
    struct Description: Sendable {
        /// The flag.
        let flag: SystemDiagnostics
        /// Its name, as Core Location has it.
        let name: StaticString
        /// What it means: never anything about where.
        let meaning: StaticString
    }

    /// Every flag, with its name and what it means, in a fixed order, for logs.
    static let descriptions: [Description] = [
        Description(flag: .authorizationDenied, name: "authorizationDenied",
                    meaning: "the person doesn't allow location for the app"),
        Description(flag: .authorizationDeniedGlobally, name: "authorizationDeniedGlobally",
                    meaning: "Location Services are off"),
        Description(flag: .authorizationRestricted, name: "authorizationRestricted",
                    meaning: "location is restricted on this device"),
        Description(flag: .authorizationRequestInProgress, name: "authorizationRequestInProgress",
                    meaning: "the person is being asked"),
        Description(flag: .insufficientlyInUse, name: "insufficientlyInUse",
                    meaning: "the app isn't in use and has no background session"),
        Description(flag: .serviceSessionRequired, name: "serviceSessionRequired",
                    meaning: "a service session is needed"),
        Description(flag: .accuracyLimited, name: "accuracyLimited", meaning: "Precise Location is off"),
        Description(flag: .locationUnavailable, name: "locationUnavailable",
                    meaning: "the device can't tell where it is for now"),
        Description(flag: .stationary, name: "stationary", meaning: "the device is still"),
        Description(flag: .conditionLimitExceeded, name: "conditionLimitExceeded",
                    meaning: "the app watches more regions than allowed"),
        Description(flag: .conditionUnsupported, name: "conditionUnsupported",
                    meaning: "the device can't watch this region"),
        Description(flag: .persistenceUnavailable, name: "persistenceUnavailable",
                    meaning: "the region can't be kept across launches now")
    ]
}
