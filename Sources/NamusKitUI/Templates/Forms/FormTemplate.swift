import NamusKitCore
import SwiftUI

/// A form people fill in and save: an edit of their profile, an address, a report.
///
/// The app passes its sections of fields, as SwiftUI `Section`s with their headers and footers, the fields people type
/// in, in order, the problems its checks found, and its save. The template draws each section's fields together on
/// the theme's card surface, its header above the card, read as a heading, and pins the app's bar at the bottom. The
/// bar is given a ``FormProxy`` to save with: Save runs the app's save once, and the bar is disabled until it ends.
///
/// - Return moves to the next field in `fields`, scrolling it into view; from the last, it ends typing. Mark each
///   field with `formField(_:focus:)`, so the form can move its focus and find it.
/// - Save with fields in error doesn't save: a summary of what to fix shows at the top, and the first field in error
///   takes the focus and scrolls into view, or with VoiceOver on, VoiceOver moves to the summary, after each refused
///   Save. Each line of the summary names its field, then what's wrong, and takes people to the field. Check fields
///   as people type, and show each error under its field too, as a ``FormField`` does.
/// - The app's save runs in a task of its own: the form going while it runs, pushed under another screen or
///   dismissed, doesn't cut it short. Until it ends, the bar, Cancel and the fields are disabled, and the sheet can't
///   be swiped away, so the save must end: give one that waits on the network a timeout. A save that worked hides the
///   summary until people try again.
/// - A save that throws leaves the form as it was, with a banner that says so; people can save again. A
///   `CancellationError` the app throws where it stopped the save itself isn't a failure: the form says nothing.
/// - Leaving: where the form was pushed or presented, Cancel takes the place of the back button. With unsaved
///   changes it asks first, Discard Changes or Keep Editing, and the sheet can't be swiped away.
///
/// ```swift
/// @FocusState private var focus: ProfileField?
///
/// FormTemplate(
///     focus: $focus,
///     fields: [.name, .email],
///     problems: profile.problems.map { FormProblem($0.field, name: Text($0.field.title), $0.message) },
///     hasChanges: profile.hasChanges
/// ) {
///     Section("About you") {
///         FormField("Name", text: $profile.name, error: profile.error(for: .name))
///             .formField(ProfileField.name, focus: $focus)
///         FormField("Email", text: $profile.email, error: profile.error(for: .email))
///             .formField(ProfileField.email, focus: $focus)
///     }
/// } bar: { form in
///     ActionBar(primary: BarAction("Save") { form.save() })
/// } save: {
///     try await profile.save()
/// }
/// ```
///
/// VoiceOver reads the template as a container: the summary's heading, its lines, each one button, then each section's
/// header as a heading and its fields, then the bar. The template writes to the log under "ui.form-template": at
/// notice when it appears and goes and as its phase changes; at info each tap on Save, a save that worked, and the
/// answer to leaving with unsaved changes; at warning a save stopped by fields in error, with how many; and at error a
/// save that threw, with the error's type and case. Never a field's name or words, what was typed or the error's
/// description.
///
/// - Made of: the template frame, a scroll view of the templates' summary of what to fix and the grouped sections on
///   the theme's card surface, a ``Banner`` when a save fails, a confirmation dialog on Cancel, ``SkeletonBlock``s
///   while loading, and the theme's background surface and standard motion.
/// - Used by: an app's profile, address, sign-up and report forms.
public struct FormTemplate<Field: Hashable, Sections: View, Bar: View, Failure: View>: View {
    private let focus: FocusState<Field?>.Binding
    private let fields: [Field]
    private let problems: [FormProblem<Field>]
    private let hasChanges: Bool
    private let phase: ContentPhase
    private let save: @MainActor () async throws -> Void
    private let sections: Sections
    private let bar: (FormProxy) -> Bar
    private let failure: Failure

    @State private var saving = FormSaveState()
    @State private var isAskingToLeave = false
    @AccessibilityFocusState private var isSummaryFocused: Bool

    /// Creates a form.
    ///
    /// - Parameters:
    ///   - focus: Which field has the keyboard's focus: the app's `FocusState`, which the form moves.
    ///   - fields: The fields people type in, in the order Return moves through them.
    ///   - problems: The fields in error and what's wrong with each, in the order the summary lists them: a field
    ///     with two problems shows its first. None by default.
    ///   - hasChanges: Whether people changed anything since the form opened or last saved: leaving asks first while
    ///     they have. False by default.
    ///   - phase: What the form's content is doing, such as loading what it edits: loaded by default.
    ///   - sections: The sections of fields, as `Section`s with their headers and footers.
    ///   - bar: The pinned bar at the bottom, built with the proxy that saves, which draws its own surface, as an
    ///     ``ActionBar`` does.
    ///   - failure: What shows when the form's content failed to load. Nothing by default.
    ///   - save: The app's save, which Save runs once there are no problems; a throw shows that it failed, but a
    ///     `CancellationError` where the app stopped it itself isn't a failure. It must end, as the bar, Cancel and
    ///     the fields wait for it: give a save that waits on the network a timeout. Last, so it follows the views as a
    ///     trailing closure.
    public init(
        focus: FocusState<Field?>.Binding,
        fields: [Field],
        problems: [FormProblem<Field>] = [],
        hasChanges: Bool = false,
        phase: ContentPhase = .loaded,
        @ViewBuilder sections: () -> Sections,
        @ViewBuilder bar: @escaping (FormProxy) -> Bar,
        @ViewBuilder failure: () -> Failure = { EmptyView() },
        save: @escaping @MainActor () async throws -> Void
    ) {
        self.focus = focus
        self.fields = fields
        self.problems = problems
        self.hasChanges = hasChanges
        self.phase = phase
        self.save = save
        self.sections = sections()
        self.bar = bar
        self.failure = failure()
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isPresented) private var isPresented
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @EnvironmentLog private var log

    /// The form.
    public var body: some View {
        ScrollViewReader { reader in
            TemplateFrame(
                FormTemplateEvents.self,
                phase: phase,
                refresh: nil
            ) { arrangement in
                ScrollView {
                    VStack(alignment: .leading, spacing: theme.spacing.large) {
                        Banner(
                            FormTemplateLook.saveFailedWords,
                            systemImage: "exclamationmark.triangle",
                            tone: .danger,
                            isPresented: $saving.hasFailed
                        )
                        .id(FormTemplateLook.Anchor.top)
                        if TemplateProblemsLook.shows(
                            saving.tries,
                            fieldCount: TemplateProblemsLook.fieldCount(of: problems)
                        ) {
                            TemplateProblemSummary(problems: problems, isFocused: $isSummaryFocused) { field in
                                show(field, with: reader)
                            }
                        }
                        TemplateSectionList(sections: sections, style: .grouped)
                    }
                    .disabled(saving.isSaving)
                    .padding(.horizontal, arrangement.readableInset(in: arrangement.width))
                    .padding(.vertical, theme.spacing.large)
                }
                .onSubmit {
                    moveOn(with: reader)
                }
            } placeholder: { arrangement in
                TemplateSectionsPlaceholder(style: .grouped)
                    .padding(.horizontal, arrangement.readableInset(in: arrangement.width))
                    .padding(.vertical, theme.spacing.large)
            } empty: {
                EmptyView()
            } failure: {
                failure
            } top: {
                EmptyView()
            } bottom: {
                bar(FormProxy(isSaving: saving.isSaving) { startSaving(with: reader) })
                    .disabled(saving.isSaving)
            }
            .onChange(of: saving.hasFailed) { _, hasFailed in
                guard hasFailed else { return }
                withAnimation(theme.motion.animation(.standard)) {
                    reader.scrollTo(FormTemplateLook.Anchor.top, anchor: .top)
                }
            }
            .focusesProblemSummary(after: saving.tries.refusals, $isSummaryFocused)
        }
        .navigationBarBackButtonHidden(isPresented)
        .interactiveDismissDisabled(FormTemplateLook.holdsSheet(hasChanges: hasChanges, isSaving: saving.isSaving))
        .toolbar {
            if isPresented {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        leave()
                    } label: {
                        Text(KitWords.cancel)
                    }
                    .disabled(saving.isSaving)
                    .confirmationDialog(
                        Text(FormTemplateLook.discardQuestion),
                        isPresented: $isAskingToLeave,
                        titleVisibility: .visible
                    ) {
                        Button(role: .destructive) {
                            FormTemplateLook.answer(discards: true, events: FormTemplateEvents(log: log)) { dismiss() }
                        } label: {
                            Text(FormTemplateLook.discardWords)
                        }
                        Button(role: .cancel) {
                            FormTemplateLook.answer(discards: false, events: FormTemplateEvents(log: log)) {
                                dismiss()
                            }
                        } label: {
                            Text(FormTemplateLook.keepEditingWords)
                        }
                    }
                }
            }
        }
    }

    /// Save, from the bar: ignored while a save runs; with fields in error, shows what to fix and, without VoiceOver,
    /// moves to the first field in error, while VoiceOver moves to the summary once it's drawn; otherwise runs the
    /// app's save.
    private func startSaving(with reader: ScrollViewProxy) {
        let start = FormTemplateLook.save(
            $saving,
            problemCount: TemplateProblemsLook.fieldCount(of: problems),
            events: FormTemplateEvents(log: log),
            save: save
        )
        if start == .refused, !isVoiceOverOn, let field = TemplateProblemsLook.firstField(of: problems) {
            show(field, with: reader)
        }
    }

    /// Return: moves the focus to the field after the focused one and scrolls it into view, or from the last ends
    /// typing.
    private func moveOn(with reader: ScrollViewProxy) {
        guard let next = FormTemplateLook.next(after: focus.wrappedValue, in: fields) else {
            focus.wrappedValue = nil
            return
        }
        show(next, with: reader)
    }

    /// Gives `field` the focus and scrolls it into view, in the theme's motion.
    private func show(_ field: Field, with reader: ScrollViewProxy) {
        TemplateProblemsLook.show(field, focus: focus, in: reader, animation: theme.motion.animation(.standard))
    }

    /// Cancel: leaves at once, or with unsaved changes asks first.
    private func leave() {
        switch FormTemplateLook.leaving(hasChanges: hasChanges) {
        case .asks: isAskingToLeave = true
        case .leaves: dismiss()
        }
    }
}

/// What a form's bar saves with: whether the app's save is running, and Save.
///
/// The template gives the bar one as it draws it. Save with fields in error shows what to fix instead of saving, and
/// does nothing while a save runs.
@MainActor
public struct FormProxy {
    private let start: @MainActor () -> Void

    /// Whether the app's save is running: the bar is disabled until it ends.
    public let isSaving: Bool

    /// A proxy that saves through `start`, while a save is running or not, as `isSaving` says.
    init(isSaving: Bool, start: @escaping @MainActor () -> Void) {
        self.isSaving = isSaving
        self.start = start
    }

    /// Saves: runs the app's save where no field is in error; where some are, shows what to fix and takes people
    /// there; while a save runs, does nothing.
    public func save() {
        start()
    }
}
