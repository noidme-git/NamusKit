import NamusKitUI
import SwiftUI

/// The states the form for one's own profile is shown in: as saved; with changes not saved yet; with fields in error;
/// with as many interests as it takes; with changes whose save fails; a failed load; and loading.
enum ProfileEditState: PageState {
    case editing
    case unsavedChanges
    case fieldsInError
    case interestLimit
    case saveFails
    case failed
    case loading

    static let gallery = ProfileEditState.editing
}

/// The fields people type in on the profile's form, in the order Return moves through them.
enum ProfileField: Hashable, CaseIterable {
    case name
    case about
    case work
    case phone

    /// The field's name as people see it: its label, or its section's heading for the number.
    var title: String {
        switch self {
        case .name: "Name"
        case .about: "About you"
        case .work: "Work"
        case .phone: "Mobile number"
        }
    }
}

/// One's own profile as its form edits it: what was saved, what the form holds now, and the checks on it. A value
/// the page keeps; every change goes through it, and Save keeps what it holds as saved.
struct ProfileDraft: Equatable {
    /// What the form holds.
    struct Fields: Equatable {
        /// The name shown on the profile.
        var name = "Kavya"
        /// A few lines in the person's own words.
        var about = "Designs apps for a living and bakes bread at weekends. Looking for someone kind and curious."
        /// What the person does.
        var work = "Product designer"
        /// The country calling code of the number.
        var callingCode = SamplePhoneNumber.callingCode
        /// The mobile number, without its calling code.
        var phone = SamplePhoneNumber.digits
        /// The interests chosen, by identifier.
        var interests: Set<String> = ["travel", "music", "cooking"]
        /// Whether people whose interest the person accepts may see the number: off until they turn it on.
        var showsNumber = false
        /// Whether the profile has a photo.
        var hasPhoto = true
    }

    /// A save the sample's server refused, or one tried before the profile loaded.
    struct SaveError: Error {}

    /// The most characters a name takes.
    static let nameLimit = 50
    /// The most characters the words about oneself take.
    static let aboutLimit = 300
    /// The most interests a profile shows.
    static let interestLimit = 5
    /// The interests to choose from.
    static let interestOptions = [
        "travel", "music", "cooking", "reading", "yoga", "cricket", "photography", "painting", "hiking", "films"
    ].map { FilterFacet.Option(id: $0, title: Text(verbatim: PageNames.words($0))) }

    /// What the form holds now.
    var fields: Fields
    /// What was last saved.
    private var saved: Fields
    /// What the form shows: the profile, or its load's phase.
    private(set) var phase = ContentPhase.loaded
    private let savingFails: Bool

    /// The draft in `state`.
    init(_ state: ProfileEditState) {
        let saved = Fields()
        var fields = saved
        switch state {
        case .editing, .failed, .loading:
            break
        case .unsavedChanges, .saveFails:
            fields.about = "Designs apps for a living and bakes bread at weekends."
            fields.interests.insert("hiking")
        case .fieldsInError:
            fields.name = ""
            fields.phone = String(SamplePhoneNumber.digits.prefix(5))
        case .interestLimit:
            fields.interests = ["travel", "music", "cooking", "hiking", "films"]
        }
        self.saved = saved
        self.fields = fields
        savingFails = state == .saveFails
        if state == .failed {
            phase = .failed
        } else if state == .loading {
            phase = .loading
        }
    }

    /// Whether the form shows, for Save to save it: once the profile loaded, and while offline with what it last had.
    var canSave: Bool {
        switch phase {
        case .loaded, .offline: true
        case .loading, .empty, .failed: false
        }
    }

    /// Whether the form holds anything not saved yet.
    var hasChanges: Bool {
        fields != saved
    }

    /// What a mobile number takes after the calling code chosen.
    var mobileNumber: SampleCallingCodes.MobileNumber {
        SampleCallingCodes.mobileNumber(after: fields.callingCode)
    }

    /// Whether the number reads as a mobile number after the calling code chosen.
    var isPhoneValid: Bool {
        mobileNumber.accepts(fields.phone)
    }

    /// The fields in error, in the form's order, with what's wrong with each.
    var problems: [FormProblem<ProfileField>] {
        ProfileField.allCases.compactMap { field in
            error(for: field).map { FormProblem(field, name: Text(verbatim: field.title), $0) }
        }
    }

    /// What's wrong with `field`; nil while it's fine.
    func error(for field: ProfileField) -> ValidationMessage? {
        switch field {
        case .name where fields.name.trimmingCharacters(in: .whitespaces).isEmpty:
            ValidationMessage(String("Enter your name."), reason: .missing)
        case .name where fields.name.count > Self.nameLimit:
            ValidationMessage(String("Use \(Self.nameLimit) characters or fewer."), reason: .tooLong)
        case .about where fields.about.count > Self.aboutLimit:
            ValidationMessage(String("Use \(Self.aboutLimit) characters or fewer."), reason: .tooLong)
        case .phone where !isPhoneValid:
            ValidationMessage(mobileNumber.message, reason: .format)
        default:
            nil
        }
    }

    /// Takes the photo off the profile, once saved.
    mutating func removePhoto() {
        fields.hasPhoto = false
    }

    /// Puts the sample's photo back on the profile, once saved: the sample has no photo library to choose from.
    mutating func addPhoto() {
        fields.hasPhoto = true
    }

    /// Keeps what the form holds as saved; throws where the sample's server refuses it, or before the profile loaded,
    /// keeping the changes.
    mutating func save() throws {
        guard canSave, !savingFails else { throw SaveError() }
        saved = fields
    }

    /// Loads the profile again, after a failure.
    mutating func reload() {
        phase = .loaded
    }
}

/// The form for one's own profile: the photo, the name, a few lines about oneself with a counter, work, interests up
/// to five, and the mobile number with whether people accepted may see it, off until turned on.
///
/// It fills the form template with an ``Avatar`` made editable, whose button offers to remove the photo after asking;
/// ``FormField``s with their limits and errors; a ``ChipGroup`` that stops at five; a ``PhoneField`` whose calling
/// code is chosen in a dialog; a toggle in the ``SelectionMarkToggleStyle``; and an ``ActionBar`` that saves, once the
/// profile loaded. Leaving with changes not saved asks first, as the template does.
struct ProfileEditPage: View {
    @State private var draft: ProfileDraft
    @State private var isEditingPhoto = false
    @State private var isChoosingCode = false
    @FocusState private var focus: ProfileField?

    /// The form in `state`. The state sets the page up once, as it opens; the shell draws a state it switches to
    /// afresh, with `.id(state)`.
    init(state: ProfileEditState) {
        _draft = State(initialValue: ProfileDraft(state))
    }

    var body: some View {
        FormTemplate(
            focus: $focus,
            fields: ProfileField.allCases,
            problems: draft.problems,
            hasChanges: draft.hasChanges,
            phase: draft.phase
        ) {
            Section {
                ProfileEditPhoto(name: draft.fields.name, hasPhoto: draft.fields.hasPhoto) {
                    isEditingPhoto = true
                }
            }
            Section {
                FormField(
                    Text(verbatim: ProfileField.name.title),
                    text: $draft.fields.name,
                    error: draft.error(for: .name),
                    limit: ProfileDraft.nameLimit,
                    isRequired: true
                )
                .formField(ProfileField.name, focus: $focus)
                FormField(
                    Text(verbatim: ProfileField.about.title),
                    text: $draft.fields.about,
                    help: Text(verbatim: "A few lines in your own words."),
                    error: draft.error(for: .about),
                    limit: ProfileDraft.aboutLimit,
                    axis: .vertical
                )
                .formField(ProfileField.about, focus: $focus)
                FormField(Text(verbatim: ProfileField.work.title), text: $draft.fields.work)
                    .formField(ProfileField.work, focus: $focus)
            } header: {
                Text(verbatim: "About you")
            }
            Section {
                ChipGroup(
                    Text(verbatim: "Interests"),
                    options: ProfileDraft.interestOptions,
                    selection: $draft.fields.interests,
                    limit: ProfileDraft.interestLimit
                )
            }
            Section {
                PhoneField(code: draft.fields.callingCode, number: $draft.fields.phone, isValid: draft.isPhoneValid) {
                    isChoosingCode = true
                }
                .formField(ProfileField.phone, focus: $focus)
                Toggle(String("Show my number to people I accept"), isOn: $draft.fields.showsNumber)
                    .toggleStyle(.selectionMark)
            } header: {
                Text(verbatim: ProfileField.phone.title)
            } footer: {
                Text(verbatim: draft.isPhoneValid
                    ? "No one sees your number unless you turn this on."
                    : draft.mobileNumber.message)
            }
        } bar: { form in
            Self.saveBar(for: draft, form: form)
        } failure: {
            EmptyState(
                failure: Text(verbatim: "Couldn't load your profile"),
                description: Text(verbatim: "Check your connection, then try again.")
            ) {
                draft.reload()
            }
        } save: {
            try draft.save()
        }
        .navigationTitle(Text(verbatim: "Edit Profile"))
        .confirmationDialog(String("Profile photo"), isPresented: $isEditingPhoto, titleVisibility: .visible) {
            if draft.fields.hasPhoto {
                Button(String("Remove Photo"), role: .destructive) {
                    draft.removePhoto()
                }
            } else {
                Button(String("Add Photo")) {
                    draft.addPhoto()
                }
            }
        } message: {
            Text(verbatim: draft.fields.hasPhoto
                ? "Your profile will show your initials until you add another photo."
                : "Add the sample's photo back to your profile.")
        }
        .sampleCallingCodeDialog(isPresented: $isChoosingCode, selection: $draft.fields.callingCode)
    }

    /// The bar that saves `draft` through `form`'s Save, once the profile loaded; none before, as there's nothing to
    /// save yet.
    @ViewBuilder
    static func saveBar(for draft: ProfileDraft, form: FormProxy) -> some View {
        if draft.canSave {
            ActionBar(primary: BarAction(String("Save"), systemImage: "checkmark") {
                form.save()
            })
        }
    }
}

/// The profile's photo at the top of its form, with the button that changes it.
private struct ProfileEditPhoto: View {
    let name: String
    let hasPhoto: Bool
    let edit: () -> Void

    var body: some View {
        Avatar(name, colorSeed: SamplePeople.viewerID, size: .extraLarge)
            .photo(hasPhoto ? SamplePeople.ownPhoto : nil)
            .editable(action: edit)
            .frame(maxWidth: .infinity)
    }
}

#Preview("Profile edit") {
    PagePreview(.profileEdit) { (state: ProfileEditState) in
        ProfileEditPage(state: state)
    }
}
