import Observation
import PhotosUI
import SwiftUI
import UIKit

@MainActor
@Observable
final class RecipeEditorViewModel {
    struct EditableIngredient: Identifiable {
        /// The stored ID, or a new one made once when the cook adds the row.
        let id: UUID
        var text = ""
        var quantity = ""
        var unit = ""

        init() {
            id = UUID()
        }

        init(_ ingredient: Ingredient) {
            id = ingredient.id
            text = ingredient.text
            quantity = ingredient.quantity ?? ""
            unit = ingredient.unit ?? ""
        }

        init(_ ingredient: IngredientWrite) {
            id = ingredient.id
            text = ingredient.text
            quantity = ingredient.quantity ?? ""
            unit = ingredient.unit ?? ""
        }
    }

    struct EditableInstruction: Identifiable {
        /// The stored ID, or a new one made once when the cook adds the row.
        let id: UUID
        /// Setting the text moves or removes annotations by the editing
        /// rules, finding the edit by comparing old and new text. Editors that
        /// know the exact edit call `replaceText(in:with:)` instead.
        var text = "" {
            didSet {
                guard !isSettingText, let edit = AnnotationRanges.edit(from: oldValue, to: text) else { return }
                annotations = AnnotationRanges.adjust(annotations, replacing: edit.range, withLength: edit.length)
                    .filter { $0.fits(text) }
            }
        }
        var annotations: [InstructionAnnotation] = []
        private var isSettingText = false

        /// Sets text whose annotations the caller has already adjusted.
        mutating func setTextKeepingAnnotations(_ newText: String) {
            isSettingText = true
            text = newText
            isSettingText = false
        }

        init() {
            id = UUID()
        }

        init(_ instruction: Instruction) {
            id = instruction.id
            text = instruction.text
            annotations = instruction.annotations
        }

        init(_ instruction: InstructionWrite) {
            id = instruction.id
            text = instruction.text
            annotations = instruction.annotations
        }
    }

    private(set) var recipeID: UUID?
    private(set) var expectedVersion: Int?
    var title = ""
    var sourceURL = ""
    private(set) var sourceName: String?
    var notes = ""
    var ingredients: [EditableIngredient] = []
    var instructions: [EditableInstruction] = []
    private(set) var missingFields: Set<String> = []
    private(set) var hasConflict = false
    private(set) var isLoading = false
    private(set) var isSaving = false
    private(set) var isAnnotating = false
    /// What the last Auto annotate run did, for the instructions footer.
    private(set) var autoAnnotateSummary: String?
    private(set) var errorMessage: String?
    /// A new cover, uploaded when the recipe saves.
    private(set) var pendingCoverData: Data?
    /// The cover the recipe has now.
    private(set) var coverPath: String?
    /// The saved cover goes when the recipe saves.
    private(set) var removesSavedCover = false

    private var needsInitialLoad: Bool
    private var loadedSnapshot: RecipeSnapshot?

    init(recipe: Recipe? = nil) {
        recipeID = recipe?.id
        expectedVersion = recipe?.version
        needsInitialLoad = recipe != nil
        if let recipe {
            apply(recipe)
            needsInitialLoad = true
        }
    }

    init(draft: RecipeWrite, pendingCoverData: Data? = nil) {
        recipeID = nil
        expectedVersion = nil
        title = draft.title
        sourceURL = draft.sourceURL ?? ""
        sourceName = draft.sourceName
        notes = draft.notes ?? ""
        ingredients = draft.ingredients.map(EditableIngredient.init)
        instructions = draft.instructions.map(EditableInstruction.init)
        self.pendingCoverData = pendingCoverData
        needsInitialLoad = false
    }

    /// Whether anything has changed since the recipe loaded, so leaving can
    /// ask before throwing the work away.
    var isDirty: Bool {
        if pendingCoverData != nil || removesSavedCover { return true }

        guard let loadedSnapshot else { return hasTypedContent }

        return title != loadedSnapshot.title
            || sourceURL.nilIfBlank != loadedSnapshot.sourceURL
            || notes.nilIfBlank != loadedSnapshot.notes
            || editedIngredients != loadedSnapshot.ingredients
            || ingredients.map(\.id) != loadedSnapshot.ingredientIDs
            || instructions.map(\.text) != loadedSnapshot.instructions
            || instructions.map(\.id) != loadedSnapshot.instructionIDs
            || instructions.map(\.annotations) != loadedSnapshot.annotations
    }

    func autoAnnotate(using store: RecipeStore, undoManager: UndoManager?) async {
        isAnnotating = true
        errorMessage = nil
        defer { isAnnotating = false }

        do {
            let found = try await store.findAnnotations(in: writeValues(status: .draft))
            applyFoundAnnotations(found, undoManager: undoManager)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Adds Auto annotate's matches as one undoable change and returns how
    /// many it added. A match is skipped if its text changed while the
    /// request was out, its ingredient is gone, or it overlaps an
    /// annotation the step already has.
    @discardableResult
    func applyFoundAnnotations(_ found: [FoundAnnotation], undoManager: UndoManager?) -> Int {
        let added = addAnnotations(found.compactMap { match in
            match.annotation(id: UUID()).map { (match.instructionID, $0) }
        })
        if !added.isEmpty {
            registerUndo(removing: added, undoManager: undoManager)
        }
        autoAnnotateSummary = switch added.count {
        case 0: "No new matches."
        case 1: "Annotated 1 match."
        default: "Annotated \(added.count) matches."
        }
        return added.count
    }

    private func addAnnotations(_ candidates: [(instructionID: UUID, annotation: InstructionAnnotation)])
        -> [(instructionID: UUID, annotation: InstructionAnnotation)]
    {
        let ingredientIDs = Set(ingredients.map(\.id))
        var added: [(instructionID: UUID, annotation: InstructionAnnotation)] = []
        for (instructionID, annotation) in candidates {
            guard let index = instructions.firstIndex(where: { $0.id == instructionID }),
                  annotation.fits(instructions[index].text),
                  !instructions[index].annotations.contains(where: { $0.overlaps(annotation) })
            else { continue }
            if case let .ingredient(link) = annotation, !ingredientIDs.contains(link.ingredientID) { continue }
            instructions[index].annotations.append(annotation)
            instructions[index].annotations.sort { $0.range.location < $1.range.location }
            added.append((instructionID, annotation))
        }
        return added
    }

    /// Undo removes exactly the run's annotations, so later edits stay; redo
    /// adds back those that still fit.
    private func registerUndo(
        removing run: [(instructionID: UUID, annotation: InstructionAnnotation)],
        undoManager: UndoManager?
    ) {
        undoManager?.registerUndo(withTarget: self) { editor in
            MainActor.assumeIsolated {
                let ids = Set(run.map(\.annotation.id))
                for index in editor.instructions.indices {
                    editor.instructions[index].annotations.removeAll { ids.contains($0.id) }
                }
                editor.autoAnnotateSummary = nil
                undoManager?.registerUndo(withTarget: editor) { editor in
                    MainActor.assumeIsolated {
                        let restored = editor.addAnnotations(run)
                        editor.registerUndo(removing: restored, undoManager: undoManager)
                    }
                }
                undoManager?.setActionName("Auto Annotate")
            }
        }
        undoManager?.setActionName("Auto Annotate")
    }

    /// Removes ingredients and the annotations that link them; the
    /// instruction text stays.
    func removeIngredients(atOffsets offsets: IndexSet) {
        let removed = Set(offsets.map { ingredients[$0].id })
        ingredients.remove(atOffsets: offsets)
        for index in instructions.indices {
            instructions[index].annotations.removeAll {
                if case let .ingredient(link) = $0 { removed.contains(link.ingredientID) } else { false }
            }
        }
    }

    /// A recipe that was never saved counts as changed once it holds
    /// anything, so an empty one can be abandoned without a prompt.
    private var hasTypedContent: Bool {
        title.nilIfBlank != nil
            || sourceURL.nilIfBlank != nil
            || notes.nilIfBlank != nil
            || editedIngredients.contains { $0 != .init(text: "", quantity: nil, unit: nil) }
            || instructions.contains { !$0.text.isEmpty }
    }

    private var editedIngredients: [RecipeSnapshot.IngredientSnapshot] {
        ingredients.map {
            RecipeSnapshot.IngredientSnapshot(
                text: $0.text,
                quantity: $0.quantity.nilIfBlank,
                unit: $0.unit.nilIfBlank
            )
        }
    }

    func load(using store: RecipeStore) async {
        guard needsInitialLoad, let recipeID else { return }
        needsInitialLoad = false
        isLoading = true
        defer { isLoading = false }

        do {
            apply(try await store.recipe(id: recipeID))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func save(using store: RecipeStore, status: RecipeStatus) async -> Bool {
        isSaving = true
        missingFields = []
        hasConflict = false
        errorMessage = nil
        defer { isSaving = false }

        do {
            let saved = try await store.save(
                id: recipeID,
                expectedVersion: expectedVersion,
                values: writeValues(status: status)
            )
            apply(saved)
            do {
                if let pendingCoverData {
                    coverPath = try await store.uploadCover(pendingCoverData, for: saved)
                    self.pendingCoverData = nil
                } else if removesSavedCover {
                    try await store.removeCover(from: saved)
                    coverPath = nil
                }
                removesSavedCover = false
            } catch {
                errorMessage = "The recipe was saved, but its cover didn't change. "
                    + "Tap Save or Publish to retry."
                return false
            }
            return true
        } catch RecipeError.conflict {
            hasConflict = true
        } catch RecipeError.incomplete(let fields) {
            missingFields = Set(fields)
        } catch {
            errorMessage = error.localizedDescription
        }
        return false
    }

    func confirmCurrentRecipe(using store: RecipeStore) async -> Bool {
        guard let recipeID, loadedSnapshot != nil else { return true }

        do {
            return acceptsCurrentRecipe(try await store.recipe(id: recipeID))
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func acceptsCurrentRecipe(_ recipe: Recipe) -> Bool {
        guard loadedSnapshot == RecipeSnapshot(recipe) else {
            hasConflict = true
            return false
        }
        return true
    }

    func reload(using store: RecipeStore) async {
        guard let recipeID else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            apply(try await store.recipe(id: recipeID))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Whether the cover to show is the one already saved.
    var showsSavedCover: Bool {
        coverPath != nil && pendingCoverData == nil && !removesSavedCover
    }

    func chooseCover(_ jpeg: Data) {
        pendingCoverData = jpeg
    }

    /// Clears whichever cover shows: a new one, and the saved one with it.
    func removeCover() {
        pendingCoverData = nil
        removesSavedCover = coverPath != nil
    }

    private func apply(_ recipe: Recipe) {
        recipeID = recipe.id
        expectedVersion = recipe.version
        coverPath = recipe.coverPath
        title = recipe.title
        sourceURL = recipe.sourceURL ?? ""
        sourceName = recipe.sourceName
        notes = recipe.notes ?? ""
        ingredients = recipe.ingredients.map(EditableIngredient.init)
        instructions = recipe.instructions.map(EditableInstruction.init)
        loadedSnapshot = RecipeSnapshot(recipe)
        missingFields = []
        hasConflict = false
        errorMessage = nil
    }

    func writeValues(status: RecipeStatus) -> RecipeWrite {
        RecipeWrite(
            title: title,
            sourceURL: sourceURL.nilIfBlank,
            sourceName: sourceName,
            notes: notes.nilIfBlank,
            status: status,
            ingredients: ingredients.map {
                IngredientWrite(
                    id: $0.id,
                    text: $0.text,
                    quantity: $0.quantity.nilIfBlank,
                    unit: $0.unit.nilIfBlank
                )
            },
            instructions: instructions.map {
                InstructionWrite(id: $0.id, text: $0.text, annotations: $0.annotations)
            }
        )
    }
}

struct RecipeEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.undoManager) private var undoManager
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var editor: RecipeEditorViewModel
    @State private var showsExitConfirmation = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var coverError: String?

    let store: RecipeStore
    let showsImportSummary: Bool
    let importWarnings: [String]
    let onSaved: () -> Void

    init(
        store: RecipeStore,
        recipe: Recipe? = nil,
        draft: RecipeWrite? = nil,
        pendingCoverData: Data? = nil,
        showsImportSummary: Bool = false,
        importWarnings: [String] = [],
        onSaved: @escaping () -> Void = {}
    ) {
        self.store = store
        self.showsImportSummary = showsImportSummary
        self.importWarnings = importWarnings
        self.onSaved = onSaved
        if let recipe {
            _editor = State(initialValue: RecipeEditorViewModel(recipe: recipe))
        } else if let draft {
            _editor = State(
                initialValue: RecipeEditorViewModel(
                    draft: draft,
                    pendingCoverData: pendingCoverData
                )
            )
        } else {
            _editor = State(initialValue: RecipeEditorViewModel())
        }
    }

    var body: some View {
        @Bindable var editor = editor

        Form {
            importSummary
            coverSection
            feedback

            Section {
                TextField("Title", text: $editor.title)
                    .accessibilityIdentifier("recipe-title")
                    .validationBorder(editor.missingFields.contains("title"))

                TextField("Source URL", text: $editor.sourceURL)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .accessibilityIdentifier("recipe-source-url")

                TextEditor(text: $editor.notes)
                    .frame(minHeight: 90)
                    .accessibilityLabel("Notes")
                    .accessibilityIdentifier("recipe-notes")
            } header: {
                Text("Recipe")
            } footer: {
                if editor.missingFields.contains("title") {
                    Text("Add a title before publishing.")
                        .foregroundStyle(UniColor.destructive)
                }
            }

            ingredientsSection
            instructionsSection
        }
        .environment(\.editMode, .constant(.active))
        .uniCanvasBackground()
        .navigationTitle(editor.recipeID == nil ? "New Recipe" : "Edit Recipe")
        .toolbar {
            UniToolbarItem(placement: .cancellationAction) {
                UniCloseButton { close() }
                    .accessibilityIdentifier("recipe-close")
            }

            UniToolbarItem(placement: .primaryAction) {
                HStack(spacing: UniSpace.s3) {
                    UniTextButton("Save", tint: UniColor.ink2) {
                        submit(as: .draft)
                    }
                    .accessibilityIdentifier("recipe-save")

                    UniTextButton("Publish") {
                        submit(as: .published)
                    }
                    .accessibilityIdentifier("recipe-publish")
                }
                .disabled(editor.isSaving || editor.isLoading)
            }
        }
        .overlay {
            if editor.isLoading {
                ProgressView("Loading recipe")
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .navigationBarBackButtonHidden(true)
        .interactiveDismissDisabled(editor.isDirty)
        .confirmationDialog(
            "Keep this draft?",
            isPresented: $showsExitConfirmation,
            titleVisibility: .visible
        ) {
            Button("Save draft") { submit(as: .draft) }
            Button("Discard changes", role: .destructive) { dismiss() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Saving keeps it as a draft, even when it is unfinished.")
        }
        .hidesDock()
        .task { await editor.load(using: store) }
        .onChange(of: selectedPhoto) { _, item in
            guard let item else { return }
            Task { await loadCover(from: item) }
        }
    }

    private var coverSection: some View {
        let hasCover = editor.pendingCoverData != nil || editor.showsSavedCover

        return Section {
            coverPreview

            PhotosPicker(selection: $selectedPhoto, matching: .images) {
                Label(hasCover ? "Replace photo" : "Choose photo", systemImage: "photo.badge.plus")
            }
            .accessibilityIdentifier("recipe-choose-cover")

            if hasCover {
                Button("Remove cover", systemImage: "trash", role: .destructive) {
                    editor.removeCover()
                }
                .accessibilityIdentifier("recipe-remove-cover")
            }
        } header: {
            Text("Cover")
        } footer: {
            if let coverError {
                Text(coverError)
                    .foregroundStyle(UniColor.destructive)
            } else if editor.pendingCoverData != nil || editor.removesSavedCover {
                Text("The cover changes when you save or publish.")
            }
        }
    }

    @ViewBuilder
    private var coverPreview: some View {
        if let data = editor.pendingCoverData, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))
                .accessibilityLabel("New cover image")
        } else if editor.showsSavedCover, let recipeID = editor.recipeID {
            RecipeCoverImage(
                path: editor.coverPath,
                refreshID: store.coverRefreshID(for: recipeID),
                contentMode: .fit
            )
            .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))
        }
    }

    private func loadCover(from item: PhotosPickerItem) async {
        defer { selectedPhoto = nil }
        coverError = nil
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw CoverError.notImage
            }
            editor.chooseCover(try CoverUpload.prepare(data: data, contentTypes: item.supportedContentTypes))
        } catch {
            coverError = error.localizedDescription
        }
    }

    @ViewBuilder
    private var importSummary: some View {
        if showsImportSummary {
            Section {
                if let url = URL(string: editor.sourceURL) {
                    Link(destination: url) {
                        Label(
                            editor.sourceName ?? editor.sourceURL,
                            systemImage: "link"
                        )
                    }
                }

                if !importWarnings.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(
                            "Some details were not found",
                            systemImage: "exclamationmark.triangle"
                        )
                        .font(UniFont.title2.font)
                        Text(importWarnings.joined(separator: ", "))
                            .font(UniFont.bodySmall.font)
                    }
                    .foregroundStyle(UniColor.active)
                }
            } header: {
                Text("Imported recipe")
            }
        }
    }

    @ViewBuilder
    private var feedback: some View {
        if editor.hasConflict {
            Section {
                Text("This recipe changed elsewhere. Your edits are still here.")
                    .foregroundStyle(UniColor.destructive)
                Button("Reload") {
                    Task { await editor.reload(using: store) }
                }
                .accessibilityIdentifier("recipe-reload")
            } header: {
                Text("Save conflict")
            }
        } else if let errorMessage = editor.errorMessage {
            Section {
                Text(errorMessage)
                    .foregroundStyle(UniColor.destructive)
            }
        }
    }

    private var ingredientsSection: some View {
        Section {
            ForEach($editor.ingredients) { $ingredient in
                IngredientEditorRow(ingredient: $ingredient)
            }
            .onDelete { editor.removeIngredients(atOffsets: $0) }
            .onMove { editor.ingredients.move(fromOffsets: $0, toOffset: $1) }

            Button("Add ingredient", systemImage: "plus") {
                editor.ingredients.append(.init())
            }
            .accessibilityIdentifier("recipe-add-ingredient")
        } header: {
            Text("Ingredients")
                .foregroundStyle(
                    editor.missingFields.contains("ingredients") ? UniColor.destructive : Color.primary
                )
        } footer: {
            if editor.missingFields.contains("ingredients") {
                Text("Add at least one ingredient before publishing.")
                    .foregroundStyle(UniColor.destructive)
            }
        }
    }

    @ViewBuilder
    private var autoAnnotateFeedback: some View {
        if let summary = editor.autoAnnotateSummary {
            HStack(spacing: UniSpace.s2) {
                Text(summary)
                if undoManager?.undoActionName == "Auto Annotate" {
                    Button("Undo") { undoManager?.undo() }
                        .accessibilityIdentifier("recipe-auto-annotate-undo")
                }
            }
        }
    }

    private var instructionsSection: some View {
        Section {
            ForEach($editor.instructions) { $instruction in
                InstructionEditorRow(instruction: $instruction, ingredients: editor.ingredients) {
                    Task { await editor.autoAnnotate(using: store, undoManager: undoManager) }
                }
            }
            .onDelete { editor.instructions.remove(atOffsets: $0) }
            .onMove { editor.instructions.move(fromOffsets: $0, toOffset: $1) }

            Button("Add instruction", systemImage: "plus") {
                editor.instructions.append(.init())
            }
            .accessibilityIdentifier("recipe-add-instruction")

            Button("Auto annotate", systemImage: "wand.and.sparkles") {
                Task { await editor.autoAnnotate(using: store, undoManager: undoManager) }
            }
            .disabled(editor.instructions.isEmpty || editor.isAnnotating)
            .accessibilityHint("Links ingredient names and durations in the steps")
            .accessibilityIdentifier("recipe-auto-annotate")
        } header: {
            Text("Instructions")
                .foregroundStyle(
                    editor.missingFields.contains("instructions") ? UniColor.destructive : Color.primary
                )
        } footer: {
            VStack(alignment: .leading, spacing: UniSpace.s1) {
                if editor.missingFields.contains("instructions") {
                    Text("Add at least one instruction before publishing.")
                        .foregroundStyle(UniColor.destructive)
                }
                autoAnnotateFeedback
            }
        }
    }

    /// Leaving with unsaved work asks first. A save that hits a conflict
    /// keeps the editor open, so typed text survives to the conflict sheet.
    private func close() {
        if editor.isDirty {
            showsExitConfirmation = true
        } else {
            dismiss()
        }
    }

    private func submit(as status: RecipeStatus) {
        Task {
            guard await editor.confirmCurrentRecipe(using: store) else { return }
            if await editor.save(using: store, status: status) {
                onSaved()
                dismiss()
            }
        }
    }
}

struct RecipeSnapshot: Equatable {
    struct IngredientSnapshot: Equatable {
        let text: String
        let quantity: String?
        let unit: String?
    }

    let title: String
    let sourceURL: String?
    let sourceName: String?
    let notes: String?
    let status: String
    let version: Int
    let ingredients: [IngredientSnapshot]
    /// Child IDs in order, so moving two identical rows still counts as a change.
    let ingredientIDs: [UUID]
    let instructions: [String]
    let instructionIDs: [UUID]
    let annotations: [[InstructionAnnotation]]

    init(_ recipe: Recipe) {
        title = recipe.title
        sourceURL = recipe.sourceURL
        sourceName = recipe.sourceName
        notes = recipe.notes
        status = recipe.status.rawValue
        version = recipe.version
        ingredients = recipe.ingredients.map {
            IngredientSnapshot(text: $0.text, quantity: $0.quantity, unit: $0.unit)
        }
        ingredientIDs = recipe.ingredients.map(\.id)
        instructions = recipe.instructions.map(\.text)
        instructionIDs = recipe.instructions.map(\.id)
        annotations = recipe.instructions.map(\.annotations)
    }
}

private struct IngredientEditorRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Binding var ingredient: RecipeEditorViewModel.EditableIngredient

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                fields
            } else {
                HStack {
                    ThumbnailPlaceholder()
                    fields
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var fields: some View {
        VStack(spacing: 8) {
            TextField("Ingredient", text: $ingredient.text)
                .accessibilityIdentifier("recipe-ingredient-\(ingredient.id)")
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack {
                        quantityField
                        unitField
                    }
                } else {
                    HStack {
                        quantityField
                        unitField
                    }
                }
            }
        }
    }

    private var quantityField: some View {
        TextField("Quantity", text: $ingredient.quantity)
            .accessibilityIdentifier("recipe-ingredient-quantity-\(ingredient.id)")
    }

    private var unitField: some View {
        TextField("Unit", text: $ingredient.unit)
            .accessibilityIdentifier("recipe-ingredient-unit-\(ingredient.id)")
    }
}

private struct InstructionEditorRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Binding var instruction: RecipeEditorViewModel.EditableInstruction
    let ingredients: [RecipeEditorViewModel.EditableIngredient]
    let autoAnnotate: () -> Void
    /// The selection a timer is being chosen for.
    @State private var timerSelection: NSRange?

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                instructionField
            } else {
                HStack(alignment: .top, spacing: 12) {
                    ThumbnailPlaceholder()
                    instructionField
                }
            }
        }
        .padding(.vertical, 4)
        .sheet(isPresented: Binding(get: { timerSelection != nil }, set: { if !$0 { timerSelection = nil } })) {
            if let selection = timerSelection {
                TimerDurationPicker(selectedText: selectedText(selection)) { duration in
                    instruction.addTimer(duration, selection: selection)
                }
                .presentationDetents([.medium, .large])
            }
        }
    }

    private var instructionField: some View {
        AnnotatedInstructionEditor(
            instruction: $instruction,
            ingredients: ingredients,
            chooseDuration: { timerSelection = $0 },
            autoAnnotate: autoAnnotate
        )
        .frame(minHeight: 44, alignment: .topLeading)
        .overlay(alignment: .topLeading) {
            if instruction.text.isEmpty {
                Text("Instruction")
                    .foregroundStyle(.tertiary)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    private func selectedText(_ selection: NSRange) -> String? {
        let text = instruction.text as NSString
        guard selection.length > 0, NSMaxRange(selection) <= text.length else { return nil }
        return text.substring(with: selection)
    }
}

private struct ThumbnailPlaceholder: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(.quaternary)
            .frame(width: 48, height: 48)
            .overlay {
                Image(systemName: "photo")
                    .foregroundStyle(.tertiary)
            }
            .accessibilityHidden(true)
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

private extension View {
    @ViewBuilder
    func validationBorder(_ isInvalid: Bool) -> some View {
        if isInvalid {
            overlay {
                RoundedRectangle(cornerRadius: 5)
                    .stroke(UniColor.destructive, lineWidth: 1)
            }
        } else {
            self
        }
    }
}
