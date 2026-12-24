import NamusKitCore
import SwiftUI

/// One titled part of a person's profile, such as About, Basics, Family, Education and career or Lifestyle: the
/// person's own words, which open to their full length, then labelled facts, some hidden until the person viewing may
/// see them, and a button that asks for those.
///
/// The app passes the title, the words and the facts, each shown or concealed as ``Fact`` says; the section keeps their
/// order, and shows nothing where it has neither words nor facts. A concealed fact reads as hidden, never its value,
/// which the app keeps off the device until it may show it. Where a fact is hidden and the app gives a way to ask, the
/// section ends with a button, "Request Details" or the app's words; once asked, ``GateState/requested``, it says
/// "Requested" and takes no taps, and once allowed, ``GateState/unlocked``, it goes.
///
/// ```swift
/// ProfileSection(
///     Text("Family"),
///     about: profile.familyNote.map { Text(verbatim: $0) },
///     facts: profile.familyFacts,
///     access: profile.detailsAccess
/// ) {
///     requests.askForDetails(of: profile.id)
/// }
/// ```
///
/// - States: words, facts or both; facts hidden; asked; allowed; nothing to show, which hides it.
/// - Interactions: More on long words; the request button.
///
/// VoiceOver reads the title as a heading, then the words, then each fact as one element, its label then its value or
/// "Hidden", then the button by its words. Each part starts at the leading edge, so it mirrors in right-to-left
/// languages, and at the accessibility text sizes each value goes under its label. It's a ``FactList``'s card, with
/// that list's padding and spacing from ``FactListTokens``. It announces nothing as the details' state changes: the
/// screen that shows every section says so once.
///
/// It writes to the log under "ui.profile-section": at info each tap on the request, with how many facts are hidden.
/// Never the title, the words or a fact. The words write their own under "ui.expandable-text".
///
/// Don't use it for facts alone, such as a product's specifications: that's a ``FactList``. Don't use it for photos
/// held back: that's ``ProfilePhotoGallery`` or ``GatedContent``.
///
/// - Made of: a ``FactList`` with the words before its facts and the request after them.
/// - Used by: an app's profile screens.
public struct ProfileSection: View {
    private let title: Text
    private let about: Text?
    private let facts: [Fact]
    private let access: GateState
    private let requestTitle: Text?
    private let onRequest: (() -> Void)?

    /// Creates one part of a person's profile.
    ///
    /// - Parameters:
    ///   - title: What the part is about, such as "Family".
    ///   - about: The person's own words about it; none by default.
    ///   - facts: Its labelled facts, in the order they show, each shown or concealed; none by default.
    ///   - access: Whether the hidden facts are hidden, asked for or allowed; hidden by default.
    ///   - requestTitle: What the button that asks for the hidden facts says; the kit's "Request Details" by default.
    ///   - onRequest: What that button does; with none, the default, the section offers no way to ask.
    public init(
        _ title: Text,
        about: Text? = nil,
        facts: [Fact] = [],
        access: GateState = .locked,
        requestTitle: Text? = nil,
        onRequest: (() -> Void)? = nil
    ) {
        self.title = title
        self.about = about
        self.facts = facts
        self.access = access
        self.requestTitle = requestTitle
        self.onRequest = onRequest
    }

    @EnvironmentLog private var log

    /// The section, or nothing where it has nothing to show.
    public var body: some View {
        if !ProfileSectionLook.isEmpty(about: about, facts: facts) {
            FactList(title, intro: about, facts: facts, footer: request)
        }
    }

    /// The button that asks for the hidden facts, where the section shows one.
    private var request: FactListFooter? {
        guard let kind = ProfileSectionLook.request(facts: facts, access: access, canRequest: onRequest != nil) else {
            return nil
        }
        let hiddenCount = ProfileSectionLook.hiddenCount(facts)
        let events = ProfileSectionEvents(log: log)
        return FactListFooter(
            title: ProfileSectionLook.requestTitle(kind, given: requestTitle),
            isEnabled: kind == .action
        ) { [onRequest] in
            guard let onRequest else { return }
            ProfileSectionLook.requestTapped(hiddenCount: hiddenCount, events: events, onRequest: onRequest)
        }
    }
}

/// When a profile's section shows, when it offers to ask for its hidden facts, what that button says, and what a tap
/// does: pure value code, but for the tap's entry.
enum ProfileSectionLook {
    /// Whether a section has nothing to show: no words and no facts.
    static func isEmpty(about: Text?, facts: [Fact]) -> Bool {
        about == nil && facts.isEmpty
    }

    /// How many of `facts` are hidden.
    static func hiddenCount(_ facts: [Fact]) -> Int {
        facts.count(where: { $0.value == .concealed })
    }

    /// The button a section ends with, as hidden content's is (``GatedContentLook/button(state:hasAction:)``), where
    /// any of `facts` is hidden: the way to ask while they're hidden and the app gives one (`canRequest`), "Requested"
    /// once asked, and none once they're allowed.
    static func request(facts: [Fact], access: GateState, canRequest: Bool) -> GatedContentLook.ButtonKind? {
        guard hiddenCount(facts) > 0 else { return nil }
        return GatedContentLook.button(state: access, hasAction: canRequest)
    }

    /// What the button says: the app's words, `given`, or the kit's "Request Details", while the person may ask, and
    /// "Requested" once they asked.
    static func requestTitle(_ kind: GatedContentLook.ButtonKind, given: Text?) -> Text {
        switch kind {
        case .action: given ?? Text(requestWords)
        case .requested: Text(GatedContentLook.requested)
        }
    }

    /// What a tap on the request does: writes it, with how many facts are hidden, then runs `onRequest`.
    static func requestTapped(hiddenCount: Int, events: ProfileSectionEvents, onRequest: () -> Void) {
        events.requestTapped(hiddenCount: hiddenCount)
        onRequest()
    }

    /// "Request Details": the button that asks for the details hidden in a part of a profile.
    static var requestWords: LocalizedStringResource {
        LocalizedStringResource(
            "Request Details",
            bundle: #bundle,
            comment: """
                The button at the end of a part of a person's profile, such as Family, that asks them to let the \
                person viewing see the details hidden there.
                """
        )
    }
}

/// What a profile's section writes to the log, under "ui.profile-section": each tap on its request, with how many
/// facts are hidden. Never the title, the words or a fact.
struct ProfileSectionEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.profile-section"

    /// Events written to `log`, under the section's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person asked for the section's hidden facts, `hiddenCount` of them.
    func requestTapped(hiddenCount: Int) {
        log.info("requestTapped hidden=\(hiddenCount)")
    }
}

#Preview("Profile section") {
    ThemesPreview {
        VStack {
            ProfileSection(
                Text(verbatim: "Family"),
                about: Text(verbatim: "A close family of four, settled in Pune for three generations."),
                facts: [
                    Fact(id: "father", label: Text(verbatim: "Father"), value: .shown(Text(verbatim: "Teacher"))),
                    Fact(id: "income", label: Text(verbatim: "Family income"), value: .concealed)
                ]
            ) {}
            ProfileSection(
                Text(verbatim: "Basics"),
                facts: [Fact(id: "income", label: Text(verbatim: "Income"), value: .concealed)],
                access: .requested
            ) {}
        }
        .frame(width: 360)
    }
}
