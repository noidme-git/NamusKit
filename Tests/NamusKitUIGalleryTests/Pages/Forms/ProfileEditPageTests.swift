import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// Editing one's own profile: what counts as a change, the checks on the name, the words about oneself and the
/// number, the cap on interests, the number kept private until chosen otherwise, saving and a save that fails, what
/// it writes, and its drawing in both directions and at the largest text size.
@MainActor
struct ProfileEditPageTests {
    /// What the person typed into the sample's form, which a log must never hold.
    private static let typed: [String] = {
        let fields = ProfileDraft(.editing).fields
        return [fields.name, fields.about, fields.work, fields.phone, "+44"]
    }()

    @Test("An untouched draft has nothing to save; a change has, until it's changed back")
    func changes() {
        var draft = ProfileDraft(.editing)
        #expect(!draft.hasChanges)
        let about = draft.fields.about
        draft.fields.about = "Weekend potter."
        #expect(draft.hasChanges)
        draft.fields.about = about
        #expect(!draft.hasChanges)
        #expect(ProfileDraft(.unsavedChanges).hasChanges)
    }

    @Test("The name is needed and at most 50 characters, About at most 300, and the number ten digits")
    func checks() {
        var draft = ProfileDraft(.fieldsInError)
        #expect(draft.problems.map(\.field) == [.name, .phone])
        #expect(draft.error(for: .name)?.reason == .missing)
        #expect(draft.error(for: .phone)?.reason == .format)
        #expect(!draft.isPhoneValid)
        draft.fields.name = String(repeating: "a", count: ProfileDraft.nameLimit + 1)
        draft.fields.about = String(repeating: "b", count: ProfileDraft.aboutLimit + 1)
        draft.fields.phone = SamplePhoneNumber.digits
        #expect(draft.problems.map(\.field) == [.name, .about])
        #expect(draft.error(for: .name)?.reason == .tooLong)
        #expect(draft.error(for: .about)?.reason == .tooLong)
        #expect(draft.isPhoneValid)
        #expect(ProfileDraft(.editing).problems.isEmpty)
        #expect(ProfileDraft.nameLimit == 50)
        #expect(ProfileDraft.aboutLimit == 300)
    }

    @Test("A mobile number takes its calling code's shape, and the message says that shape", arguments: [
        (44, SamplePhoneNumber.digits, true),
        (44, String(SamplePhoneNumber.digits.dropLast()), false),
        (91, SamplePhoneNumber.digits, true),
        (91, "6" + SamplePhoneNumber.digits.dropFirst(), true),
        (91, "5" + SamplePhoneNumber.digits.dropFirst(), false),
        (91, String(SamplePhoneNumber.digits.prefix(5)), false),
        (91, "77009a0000", false),
        (65, "81234567", true),
        (65, "91234567", true),
        (65, "61234567", false),
        (65, SamplePhoneNumber.digits, false),
        (971, "501234567", true),
        (971, "601234567", false)
    ])
    func phoneNumbers(code: Int, number: String, isValid: Bool) throws {
        var draft = ProfileDraft(.editing)
        draft.fields.callingCode = try #require(SampleCallingCodes.all.first { $0.number == code })
        draft.fields.phone = number
        #expect(draft.isPhoneValid == isValid)
        #expect(draft.error(for: .phone)?.reason == (isValid ? nil : .format))
    }

    @Test("What a form says of a number that doesn't fit names its own code's length and first digits")
    func phoneMessages() {
        let messages = SampleCallingCodes.all.map { SampleCallingCodes.mobileNumber(after: $0).message }
        #expect(messages == [
            "Enter a mobile number of 10 digits, starting with 7.",
            "Enter a mobile number of 10 digits, starting with 6, 7, 8 or 9.",
            "Enter a mobile number of 9 digits, starting with 5.",
            "Enter a mobile number of 8 digits, starting with 8 or 9."
        ])
    }

    @Test("The dialog lists each code by its flag, its region's name in the reader's language and the code as drawn")
    func callingCodeTitles() throws {
        let english = SampleCallingCodes.all.map {
            SampleCallingCodes.choiceTitle(of: $0, in: Locale(identifier: "en"))
        }
        #expect(english == [
            "🇬🇧 United Kingdom \u{2066}+44\u{2069}",
            "🇮🇳 India \u{2066}+91\u{2069}",
            "🇦🇪 United Arab Emirates \u{2066}+971\u{2069}",
            "🇸🇬 Singapore \u{2066}+65\u{2069}"
        ])
        let arabic = Locale(identifier: "ar")
        let india = try #require(SampleCallingCodes.all.first { $0.number == 91 })
        let name = try #require(arabic.localizedString(forRegionCode: "IN"))
        let digits = 91.formatted(.number.grouping(.never).locale(arabic))
        #expect(SampleCallingCodes.choiceTitle(of: india, in: arabic) == "🇮🇳 \(name) \u{2066}+\(digits)\u{2069}")
    }

    @Test("Interests stop at five: the limit state has all five chosen")
    func interests() {
        #expect(ProfileDraft.interestLimit == 5)
        #expect(ProfileDraft(.editing).fields.interests.count < ProfileDraft.interestLimit)
        #expect(ProfileDraft(.interestLimit).fields.interests.count == ProfileDraft.interestLimit)
        let offered = Set(ProfileDraft.interestOptions.map(\.id))
        #expect(ProfileDraft(.interestLimit).fields.interests.isSubset(of: offered))
    }

    @Test("The number shows to people accepted only once the person turns it on")
    func numberPrivacy() {
        #expect(!ProfileDraft(.editing).fields.showsNumber)
    }

    @Test("Removing the photo is a change to save, or to discard on leaving")
    func photo() {
        var draft = ProfileDraft(.editing)
        #expect(draft.fields.hasPhoto)
        draft.removePhoto()
        #expect(!draft.fields.hasPhoto)
        #expect(draft.hasChanges)
    }

    @Test("Saving keeps the draft as saved; a save that fails keeps the changes, to try again")
    func save() throws {
        var draft = ProfileDraft(.unsavedChanges)
        try draft.save()
        #expect(!draft.hasChanges)
        var failing = ProfileDraft(.saveFails)
        #expect(failing.hasChanges)
        #expect(throws: ProfileDraft.SaveError.self) {
            try failing.save()
        }
        #expect(failing.hasChanges)
        var failed = ProfileDraft(.failed)
        #expect(failed.phase == .failed)
        failed.reload()
        #expect(failed.phase == .loaded)
    }

    @Test("Before the profile loads there's no Save: a save keeps nothing, and the page gives no bar to start one",
          arguments: [
              (ProfileEditState.editing, true),
              (.failed, false),
              (.loading, false)
          ])
    func saveOnceLoaded(state: ProfileEditState, saves: Bool) {
        var draft = ProfileDraft(state)
        draft.fields.about = "Weekend potter."
        #expect(draft.canSave == saves)
        if saves {
            #expect(throws: Never.self) { try draft.save() }
            #expect(!draft.hasChanges)
        } else {
            #expect(throws: ProfileDraft.SaveError.self) { try draft.save() }
            #expect(draft.hasChanges, "\(state): nothing saved")
        }
        let bar = ProfileEditPage.saveBar(for: ProfileDraft(state), form: FormProxy(isSaving: false) {})
        #expect(WebsiteGallery.shownWords(in: bar) == (saves ? ["Save"] : []))
    }

    @Test("Each state is drawn under its template's phase, and nothing written carries what was typed", arguments: [
        (ProfileEditState.editing, "appeared phase=loaded"),
        (.unsavedChanges, "appeared phase=loaded"),
        (.fieldsInError, "appeared phase=loaded"),
        (.interestLimit, "appeared phase=loaded"),
        (.saveFails, "appeared phase=loaded"),
        (.failed, "appeared phase=failed"),
        (.loading, "appeared phase=loading")
    ])
    func states(state: ProfileEditState, appeared: String) {
        let entries = PageChecks.entries(of: NavigationStack { ProfileEditPage(state: state) })
        let written = PageChecks.written(entries, in: FormTemplateEvents.category)
        #expect(written.first == Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.typed)
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: ProfileEditState.allCases
    )
    func draws(state: ProfileEditState) throws {
        try PhoneScreen.expectDraws(ProfileEditPage(state: state))
    }

    @Test("At the largest text size the form still draws inside a phone's screen, in both directions")
    func largestText() throws {
        try PhoneScreen.expectDraws(
            ProfileEditPage(state: .fieldsInError).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: ProfileEditPage(state: .editing).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
