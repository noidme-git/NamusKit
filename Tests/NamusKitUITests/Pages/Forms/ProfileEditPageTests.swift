import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// Editing one's own profile: what counts as a change, the checks on the name, the words about oneself and the
/// number, the cap on interests, the number kept private until chosen otherwise, saving and a save that fails, what
/// it writes, and its drawing in both directions and at the largest text size.
@MainActor
struct ProfileEditPageTests {
    /// What the person typed into the sample's form, which a log must never hold.
    private static let typed: [String] = {
        let fields = ProfileDraft(.editing).fields
        return [fields.name, fields.about, fields.work, fields.phone, "+91"]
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
        draft.fields.phone = "9000000100"
        #expect(draft.problems.map(\.field) == [.name, .about])
        #expect(draft.error(for: .name)?.reason == .tooLong)
        #expect(draft.error(for: .about)?.reason == .tooLong)
        #expect(draft.isPhoneValid)
        #expect(ProfileDraft(.editing).problems.isEmpty)
        #expect(ProfileDraft.nameLimit == 50)
        #expect(ProfileDraft.aboutLimit == 300)
    }

    @Test("A mobile number is ten digits, the first six to nine")
    func phoneNumbers() {
        #expect(ProfileDraft.isMobileNumber("9000000100"))
        #expect(ProfileDraft.isMobileNumber("6123456789"))
        #expect(!ProfileDraft.isMobileNumber("5123456789"))
        #expect(!ProfileDraft.isMobileNumber("900000010"))
        #expect(!ProfileDraft.isMobileNumber("90000a0100"))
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
        #expect(written.first == LogCoverageTests.Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.typed)
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: ProfileEditState.allCases
    )
    func draws(state: ProfileEditState) throws {
        try PageChecks.expectDraws(ProfileEditPage(state: state))
    }

    @Test("At the largest text size the form still draws inside a phone's screen, in both directions")
    func largestText() throws {
        try PageChecks.expectDraws(
            ProfileEditPage(state: .fieldsInError).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: ProfileEditPage(state: .editing).frame(width: PageChecks.width, height: PageChecks.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
