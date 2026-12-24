import Foundation
import Testing

/// Every suite with a test that waits has a time limit, checked on every test run: a wait that never ends then fails
/// its test when the limit cancels it, instead of holding up the whole run for good.
///
/// A test waits if it's `async`. A time limit covers it when it's among the test's traits, its suite's or the traits
/// of a suite around that one. Tests in an extension are their type's, and a test outside any type is a suite of its
/// own. It reads every test target, so it sits with the highest level.
struct TimeLimitTests {
    /// The suites that wait without a time limit yet, by test target. Each entry is work to do: whoever owns the suite
    /// gives it a limit, such as `@Suite(.timeLimit(.minutes(1)))`, and deletes its entry. A test below fails on an
    /// entry whose suite has a limit now, so the list can't outlive the work.
    static let suitesWithoutALimitYet: [String: Set<String>] = [
        "NamusKitAITests": [
            "OnDeviceModelTests", "ScriptedAvailabilityTests", "ScriptedOptionsTests", "ScriptedRepliesTests",
            "ScriptedStructuredContentTests", "ScriptedToolTests"
        ],
        "NamusKitAPITests": ["RedirectGuardTests", "SigningMiddlewareTests"],
        "NamusKitAppTests": ["AppRootBrandTests", "AppRootTests"],
        "NamusKitCallsTests": ["SystemRulesTests"],
        "NamusKitContactsTests": [
            "ContactMessageTests", "ContactStoreBlockingTests", "ContactStoreContactsTests",
            "ContactStoreRedeliveryTests", "ContactStoreRequestLifetimeTests", "ContactStoreRequestsTests",
            "ContactStoreStorageTests"
        ],
        "NamusKitContactsUITests": ["StandInTests"],
        "NamusKitCoreTests": ["InMemoryLogSinkTests", "SystemLogSinkTests"],
        "NamusKitGroupsTests": [
            "GroupIDTests", "GroupStoreReceivingTests", "GroupStoreSecurityTests", "GroupStoreStorageTests",
            "GroupStoreTests", "RecordFormatTests"
        ],
        "NamusKitIdentityTests": [
            "IdentityStoreRecoveryTests", "IdentityStoreRotationTests", "IdentityStoreTests", "LogCoverageTests"
        ],
        "NamusKitLanguageTests": ["AppLoaderTests", "LimitsCeilingTests"],
        "NamusKitMediaTests": [
            "ChunkAssemblerTests", "ChunkManifestTests", "ContentHashTests", "FileChunkerTests", "MediaDescriptorTests",
            "MediaOperationTests", "PhotoProcessorTests", "PlaceholderTests", "VideoTranscoderFileTests",
            "VideoTranscoderTests", "VoiceNoteTests"
        ],
        "NamusKitNotificationsTests": ["MuteListTests", "NotifierMuteTests", "PushRegistrationTests", "ValueTests"],
        "NamusKitOnboardingUITests": [
            "OnboardingModelPreconditionTests", "OnboardingModelTests", "OnboardingPolicyTests", "PermissionSourceTests"
        ],
        "NamusKitPlacesTests": ["DecisionTests"],
        "NamusKitPlacesUITests": ["ShareJournalTests"],
        "NamusKitPurchasesTests": [
            "ClockSkewTests", "EntitlementUpdatesTests", "ErrorAndLogTests", "FamilySharingTests",
            "InMemoryMarketplaceTests", "InterruptedPurchaseTests", "ListeningTests", "OfferTests", "PlanChangeTests",
            "PurchasingTests", "RefundTests", "StorefrontTests", "SubscriptionStatusTests"
        ],
        "NamusKitRealtimeTests": ["KeptSocket"],
        "NamusKitRendererTests": ["RendererLimitsBoundsTests", "RunBudgetSpendTests"],
        "NamusKitSearchTests": [
            "SearchIndexFileChangeTests", "SearchIndexFileTests", "SearchIndexTests", "SearchIndexWritingTests"
        ],
        "NamusKitSettingsUITests": ["SettingsModelTests", "SettingsModelTransferTests"],
        "NamusKitUIGalleryTests": [
            "ChatComposerTests", "DeleteAccountPageTests", "InboxPageTests", "LockPageTests", "PageConsoleTests",
            "RequestsPageTests", "ReturnsPageTests", "ReviewsPageTests", "ShopBannerArtTests", "UpdatesPageTests"
        ],
        "NamusKitUITests": [
            "ActionTileImageTests", "AutoplayDeviceChangeTests", "AutoplayDeviceSettingsTests", "AutoplayTests",
            "AvatarPhotoTests", "AwaitedWorkTests", "BidPanelTests", "BubbleTests", "BundlePickerTests",
            "CallControlsTests", "CallOrganismTests", "CallTemplateTests", "CardStackTests", "CarouselAutoAdvanceTests",
            "CartRowTests",
            "CheckedFieldTests", "ChoiceGroupExpansionTests", "CollectionCardTests",
            "ContentMoleculeTests", "ContrastRequirementTests", "ConversationTemplateTests", "CooldownButtonTests",
            "CopyableTextTests", "CouponFieldTests", "DeliveryCheckTests",
            "EmptyStateFailureTests", "EmptyStateIllustrationTests", "FileCardTests", "FilterSheetTests",
            "FindBarTests", "FormTemplateTests", "GridTemplateTests", "LinkCardTests",
            "LinkConfirmationTests", "ListTemplateTests", "LoadedImageTests", "LocationPickerTests",
            "LockTemplateTests", "MediaMosaicTests", "MediaThumbnailTests", "NotificationRowTests",
            "OfferEntryTests", "OutcomeTemplateTests", "ParticipantGridTests",
            "PermissionPromptTests", "PhotoSlotGridTests", "PollOptionRowTests", "PreferenceFormTests",
            "PreviewMenuTests", "ProductCardTests", "ProfilePhotoGalleryTests", "ProfileTileTests",
            "PromotionListTests", "QRCodeImageTests", "QuantityStepperHapticTests", "QuoteBarTests", "QuoteBlockTests",
            "ReactionTests", "ReportFormTests", "ReportSheetTests", "RequestActionBarTests", "RequestRowTests",
            "SRGBColorTests", "SafetyMenuTests", "ScanOverlayTests", "SendButtonTests",
            "ShareCodeTemplateTests", "SheetTemplateTests", "ShelfTests", "ShipmentTimelineTests",
            "ShutterButtonGestureTests", "SignInTemplateTests", "StoryViewerTests", "SwatchPickerTests",
            "SymbolToggleHapticTests", "TemplateFrameTests", "TemplatePagerTests", "ThreadRowTests",
            "ThumbnailStripTests", "ToastTests", "TurntableTests", "VoiceClipPlayerTests",
            "ZoomableImageLetterboxTests", "ZoomableImageTests"
        ],
        "NamusKitWireTests": ["JSONParsingTests"]
    ]

    // MARK: The package

    @Test("Every suite that waits has a time limit")
    func everySuiteThatWaitsHasALimit() throws {
        var problems: [String] = []
        for (target, suites) in try Self.suitesWithoutALimit().sorted(by: { $0.key < $1.key }) {
            problems += suites.subtracting(Self.suitesWithoutALimitYet[target] ?? []).sorted().map {
                "\($0) in \(target) waits without a time limit"
            }
        }
        #expect(problems == [])
    }

    @Test("Every suite listed still waits without a time limit")
    func everyListedSuiteStillWaitsWithoutALimit() throws {
        let found = try Self.suitesWithoutALimit()
        var problems: [String] = []
        for (target, suites) in Self.suitesWithoutALimitYet.sorted(by: { $0.key < $1.key }) {
            // A target the package doesn't hold is left alone, as in a copy of the package with only some kits.
            guard let waiting = found[target] else { continue }
            problems += suites.subtracting(waiting).sorted().map {
                "\($0) in \(target) has a time limit now, or no test that waits: delete its entry"
            }
        }
        #expect(problems == [])
    }

    // MARK: The check

    @Test("A suite with a test that waits needs a limit on the suite, or on each test that waits")
    func limitsOnSuitesAndTests() {
        // Line by line, so this file's own lines don't read as tests.
        let source = [
            "@Suite(.timeLimit(.minutes(1))) struct Limited {",
            "    @Test func waits() async {}",
            "}",
            "",
            "/// A suite with its traits on lines of their own.",
            "@Suite(",
            "    \"Limited on lines of its own\",",
            "    .timeLimit(.minutes(1))",
            ")",
            "@MainActor",
            "final class LimitedOnLinesOfItsOwn {",
            "    @Test func waits() async throws {}",
            "}",
            "",
            "struct Unlimited {",
            "    @Test func waits() async {}",
            "}",
            "",
            "struct LimitedTestByTest {",
            "    @Test(.timeLimit(.minutes(1))) func waits() async {}",
            "    @Test(",
            "        \"Waits too\",",
            "        .timeLimit(.minutes(1))",
            "    )",
            "    @MainActor func waitsToo(",
            "        value: Int",
            "    ) async throws {}",
            "}",
            "",
            "struct UnlimitedTestByTest {",
            "    @Test(.timeLimit(.minutes(1))) func waits() async {}",
            "    @Test func waitsToo() async {}",
            "}"
        ].joined(separator: "\n")
        #expect(TimeLimits.suitesWithoutALimit(in: [source]) == ["Unlimited", "UnlimitedTestByTest"])
    }

    @Test("Tests in an extension are their type's, which the type's limit covers")
    func extensions() {
        let suites = [
            "@Suite(.timeLimit(.minutes(1)))",
            "struct Limited {}",
            "",
            "struct Unlimited {}"
        ].joined(separator: "\n")
        let extensions = [
            "extension Limited {",
            "    @Test func waits() async {}",
            "}",
            "",
            "extension Unlimited {",
            "    @Test func waits() async {}",
            "}"
        ].joined(separator: "\n")
        #expect(TimeLimits.suitesWithoutALimit(in: [extensions, suites]) == ["Unlimited"])
    }

    @Test("A test that doesn't wait needs no limit, and tests in comments aren't tests")
    func testsThatDontWait() {
        let source = [
            "struct DoesntWait {",
            "    @Test func runs() throws {}",
            "    @Test(arguments: [1, 2]) func runs(value: Int) {}",
            "    // @Test func waits() async {}",
            "    /// Like `@Test func waits() async {}`.",
            "    func helper() async {}",
            "}"
        ].joined(separator: "\n")
        #expect(TimeLimits.suitesWithoutALimit(in: [source]) == [])
    }

    @Test("A test outside any type is a suite of its own, named after its function")
    func testsOutsideAnyType() {
        let source = [
            "@Suite(.timeLimit(.minutes(1))) struct LimitedButEmpty {}",
            "@Test func waitsAlone() async {}",
            "",
            "@Test(.timeLimit(.minutes(1))) func waitsAloneWithALimit() async {}"
        ].joined(separator: "\n")
        #expect(TimeLimits.suitesWithoutALimit(in: [source]) == ["waitsAlone"])
    }

    // MARK: Reading the package

    /// The suites in each test target that wait without a time limit, by target, with every target the package holds.
    static func suitesWithoutALimit() throws -> [String: Set<String>] {
        let tests = PackageLayoutTests.root.appending(path: "Tests")
        var found: [String: Set<String>] = [:]
        for target in try PackageLayout.folders(in: tests) {
            let folder = tests.appending(path: target)
            let sources = try PackageLayout.files(in: folder).filter { $0.hasSuffix(".swift") }.map { path in
                try String(contentsOf: folder.appending(path: path), encoding: .utf8)
            }
            found[target] = TimeLimits.suitesWithoutALimit(in: sources)
        }
        return found
    }
}

/// Finds the suites whose tests wait with no time limit to end the wait.
enum TimeLimits {
    /// A test function, as its declaration reads.
    private struct TestFunction {
        /// The function's name.
        let name: String
        /// Whether it's `async`.
        let waits: Bool
        /// Whether a time limit is among its traits.
        let hasLimit: Bool
    }

    /// The suites in `sources`, the Swift files of one test target, that hold an `async` test with no time limit among
    /// its traits, its suite's or those of a suite around that one.
    ///
    /// It reads the package's own layout: a type's declaration and its closing brace begin their lines, and the type's
    /// attributes begin its line or sit on the lines just above it. Tests in an extension are their type's, and a test
    /// outside any type is a suite of its own, named after its function.
    static func suitesWithoutALimit(in sources: [String]) -> Set<String> {
        let declaration = #/
            (?:@.*\s)? (?:(?:public|package|internal|fileprivate|private|final|nonisolated) \s+)*
            (?<kind>struct|class|enum|actor|extension) \s+ (?<name>\w+)
            /#
        var waiting: Set<String> = []
        var limited: Set<String> = []
        for source in sources {
            let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
            var suite: String?
            for (index, line) in lines.enumerated() {
                if line.hasPrefix("}") {
                    suite = nil
                } else if line.first?.isWhitespace == false, let type = line.prefixMatch(of: declaration) {
                    if type.output.kind != "extension", attributes(above: index, in: lines).contains(".timeLimit(") {
                        limited.insert(String(type.output.name))
                    }
                    // A type whose braces close on its own line holds no tests.
                    suite = line.trimmingCharacters(in: .whitespaces).hasSuffix("}") ? nil : String(type.output.name)
                } else if line.contains("@Test"), line.prefixMatch(of: #/\s*@Test\b/#) != nil,
                          let test = test(at: index, in: lines), test.waits, test.hasLimit == false {
                    waiting.insert(suite ?? test.name)
                }
            }
        }
        return waiting.subtracting(limited)
    }

    /// Line `index` with the attributes on the lines just above it, up to a blank line, a comment or the type before.
    private static func attributes(above index: Int, in lines: [Substring]) -> String {
        let above = lines[..<index].reversed().prefix { line in
            let code = line.drop { $0.isWhitespace }
            return code.isEmpty == false && code.hasPrefix("//") == false && line.hasPrefix("}") == false
        }
        return ([lines[index]] + above).joined(separator: "\n")
    }

    /// The test whose `@Test` attribute begins line `index`: its function's name, whether it's `async`, and whether a
    /// time limit is among its traits.
    private static func test(at index: Int, in lines: [Substring]) -> TestFunction? {
        let function = #/\bfunc\s+(?<name>\w+)\s*[<(]/#
        var text = ""
        for line in lines[index...] {
            text += line
            text += "\n"
            if let found = text.firstMatch(of: function), text[found.range.upperBound...].contains("{") {
                let header = text[found.range.lowerBound...].prefix { $0 != "{" }
                return TestFunction(
                    name: String(found.output.name),
                    waits: header.contains(#/\)\s*async\b/#),
                    hasLimit: text[..<found.range.lowerBound].contains(".timeLimit(")
                )
            }
        }
        return nil
    }
}
