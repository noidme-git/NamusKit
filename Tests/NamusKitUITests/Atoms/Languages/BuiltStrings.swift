import Foundation
@testable import NamusKitUI

/// Whether the tests that read the kit's compiled strings run, and the languages they read.
///
/// A build that compiles String Catalogs (Xcode, SwiftPM's default build system) puts an `.lproj` folder for each
/// language in the kit's bundle; one that doesn't ships the raw catalog, so the kit's words read as their English keys.
/// The everyday suite skips the compiled-strings tests there. The release gate, `Tools/release-gate/run.sh`, sets
/// `NAMUSKIT_RELEASE_GATE=1`, which makes them run whatever the build, so a build that dropped the translations fails
/// the gate instead of skipping it.
enum BuiltStrings {
    /// Whether the compiled-strings tests run: the bundle holds compiled strings, or the release gate asks for them.
    static var areChecked: Bool {
        isReleaseGate || Bundle.module.path(forResource: "en", ofType: "lproj") != nil
    }

    /// Whether the release gate is running the tests.
    static var isReleaseGate: Bool {
        ProcessInfo.processInfo.environment["NAMUSKIT_RELEASE_GATE"] == "1"
    }

    /// The languages the kit ships, with the locale each is read in: India's, with Latin digits.
    static let languages: [String: Locale] = [
        "en": Locale(identifier: "en_IN"),
        "hi": Locale(identifier: "hi_IN"),
        "ta": Locale(identifier: "ta_IN"),
        "te": Locale(identifier: "te_IN")
    ]

    /// `resource` as it reads in `locale`.
    static func string(_ resource: LocalizedStringResource, in locale: Locale) -> String {
        var resource = resource
        resource.locale = locale
        return String(localized: resource)
    }
}
