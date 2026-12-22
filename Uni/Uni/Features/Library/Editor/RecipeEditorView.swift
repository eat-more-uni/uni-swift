import Observation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor
@Observable
final class RecipeEditorViewModel {
    struct EditableIngredient: Identifiable, Equatable {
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

    struct EditableInstruction: Identifiable, Equatable {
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
    private(set) var status: RecipeStatus = .draft
    var title = ""
    var sourceURL = ""
    private(set) var sourceName: String?
    var notes = ""
    var tags: [String] = []
    var tagInput = ""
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
    private(set) var tagErrorMessage: String?
    /// A new cover, uploaded when the recipe saves.
    private(set) var pendingCoverData: Data?
    /// The cover the recipe has now.
    private(set) var coverPath: String?
    /// The saved cover goes when the recipe saves.
    private(set) var removesSavedCover = false

    private var needsInitialLoad: Bool
    private var loadedSnapshot: RecipeSnapshot?
    private var newRecipeOrigin: RecipeOrigin?
    private var copiedFromRecipeID: UUID?

    init(recipe: Recipe? = nil) {
        recipeID = recipe?.id
        expectedVersion = recipe?.version
        needsInitialLoad = recipe != nil
        newRecipeOrigin = recipe == nil ? .original : nil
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
        tags = draft.tags
        newRecipeOrigin = draft.origin
        copiedFromRecipeID = draft.copiedFromRecipeID
        ingredients = draft.ingredients.map(EditableIngredient.init)
        instructions = draft.instructions.map(EditableInstruction.init)
        status = draft.status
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
            || tags != loadedSnapshot.tags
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

    func addTag(_ proposedName: String? = nil) {
        let name = (proposedName ?? tagInput)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard 1...40 ~= name.count else {
            tagErrorMessage = "Use between 1 and 40 characters."
            return
        }

        tagInput = ""
        tagErrorMessage = nil
        guard !tags.contains(where: {
            $0.caseInsensitiveCompare(name) == .orderedSame
        }) else { return }
        tags.append(name)
    }

    func removeTag(_ tag: String) {
        tags.removeAll { $0.caseInsensitiveCompare(tag) == .orderedSame }
    }

    /// A recipe that was never saved counts as changed once it holds
    /// anything, so an empty one can be abandoned without a prompt.
    private var hasTypedContent: Bool {
        title.nilIfBlank != nil
            || sourceURL.nilIfBlank != nil
            || notes.nilIfBlank != nil
            || !tags.isEmpty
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
        guard validate(status: status) else { return false }
        isSaving = true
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

    @discardableResult
    func validate(status: RecipeStatus) -> Bool {
        missingFields = []
        guard status == .published else { return true }

        if title.nilIfBlank == nil { missingFields.insert("title") }
        if ingredients.isEmpty || ingredients.contains(where: { $0.text.nilIfBlank == nil }) {
            missingFields.insert("ingredients")
        }
        if instructions.isEmpty || instructions.contains(where: { $0.text.nilIfBlank == nil }) {
            missingFields.insert("instructions")
        }
        return missingFields.isEmpty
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
        newRecipeOrigin = nil
        copiedFromRecipeID = nil
        expectedVersion = recipe.version
        status = recipe.status
        coverPath = recipe.coverPath
        title = recipe.title
        sourceURL = recipe.sourceURL ?? ""
        sourceName = recipe.sourceName
        notes = recipe.notes ?? ""
        tags = recipe.tags
        tagInput = ""
        tagErrorMessage = nil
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
            origin: newRecipeOrigin,
            copiedFromRecipeID: copiedFromRecipeID,
            tags: tags,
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

    struct EditState: Equatable {
        let title: String
        let sourceURL: String
        let notes: String
        let tags: [String]
        let ingredients: [EditableIngredient]
        let instructions: [EditableInstruction]
        let autoAnnotateSummary: String?
        let pendingCoverData: Data?
        let coverPath: String?
        let removesSavedCover: Bool
    }

    var editState: EditState {
        EditState(
            title: title,
            sourceURL: sourceURL,
            notes: notes,
            tags: tags,
            ingredients: ingredients,
            instructions: instructions,
            autoAnnotateSummary: autoAnnotateSummary,
            pendingCoverData: pendingCoverData,
            coverPath: coverPath,
            removesSavedCover: removesSavedCover
        )
    }

    func restore(_ state: EditState) {
        title = state.title
        sourceURL = state.sourceURL
        notes = state.notes
        tags = state.tags
        ingredients = state.ingredients
        instructions = state.instructions
        autoAnnotateSummary = state.autoAnnotateSummary
        pendingCoverData = state.pendingCoverData
        coverPath = state.coverPath
        removesSavedCover = state.removesSavedCover
    }
}

private enum RecipeEditorField: Hashable {
    enum IngredientPart: Hashable {
        case name
        case quantity
        case unit
    }

    case title
    case source
    case notes
    case tag
    case ingredient(UUID, IngredientPart)
    case instruction(UUID)
}

private enum RecipeEditorPage: Int, CaseIterable, Identifiable {
    case cover
    case ingredients
    case instructions

    var id: Self { self }

    var title: String {
        switch self {
        case .cover: "Cover"
        case .ingredients: "Ingredients"
        case .instructions: "Instructions"
        }
    }
}

private struct IngredientAmountTarget: Identifiable, Equatable {
    let id: UUID
}

private struct InstructionActionTarget: Identifiable, Equatable {
    let instructionID: UUID
    let selection: NSRange

    var id: UUID { instructionID }
}

private extension UTType {
    static let recipeEditorRow = UTType(exportedAs: "com.eatmoreuni.uni.recipe-editor-row")
}

struct RecipeEditorView: View {
    struct MealRecipeHandoff {
        let saved: (UUID) -> Void
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editor: RecipeEditorViewModel
    @State private var showsExitConfirmation = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var coverError: String?
    /// An imported recipe's cover blooms in as its editor zooms open.
    @State private var coverBloomed: Bool
    @State private var showsRemoveCoverConfirmation = false
    @State private var amountTarget: IngredientAmountTarget?
    @State private var ingredientTarget: InstructionActionTarget?
    @State private var timerTarget: InstructionActionTarget?
    @State private var instructionSelections: [UUID: NSRange] = [:]
    @State private var activeInstructionEditorID: UUID?
    @State private var page = RecipeEditorPage.cover
    @State private var undoStates: [RecipeEditorViewModel.EditState] = []
    @State private var redoStates: [RecipeEditorViewModel.EditState] = []
    @State private var focusedEditStart: RecipeEditorViewModel.EditState?
    @State private var draggedIngredientID: UUID?
    @State private var ingredientDragStart: RecipeEditorViewModel.EditState?
    @State private var managesIngredients = false
    @State private var draggedInstructionID: UUID?
    @State private var instructionDragStart: RecipeEditorViewModel.EditState?
    @State private var managesInstructions = false
    @FocusState private var focusedField: RecipeEditorField?

    let store: RecipeStore
    let showsImportSummary: Bool
    let importWarnings: [String]
    let showsSourceURLField: Bool
    /// False while an import builds the editor out of sight; the cover
    /// blooms once it rises.
    let isRaised: Bool
    let mealRecipe: MealRecipeHandoff?
    let onSaved: () -> Void

    init(
        store: RecipeStore,
        recipe: Recipe? = nil,
        draft: RecipeWrite? = nil,
        pendingCoverData: Data? = nil,
        showsImportSummary: Bool = false,
        importWarnings: [String] = [],
        isRaised: Bool = true,
        mealRecipe: MealRecipeHandoff? = nil,
        onSaved: @escaping () -> Void = {}
    ) {
        self.store = store
        self.showsImportSummary = showsImportSummary
        _coverBloomed = State(initialValue: !showsImportSummary)
        self.importWarnings = importWarnings
        showsSourceURLField = draft != nil || recipe?.sourceURL?.nilIfBlank != nil
        self.isRaised = isRaised
        self.mealRecipe = mealRecipe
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
        ZStack(alignment: .top) {
            GeometryReader { geometry in
                editorPager(width: geometry.size.width)
            }
            .clipped()
            .contentShape(Rectangle())
            .ignoresSafeArea(.container, edges: .bottom)

            topControls
        }
        .ignoresSafeArea(edges: .top)
        .toolbar(.hidden, for: .navigationBar)
        .uniCanvasBackground()
        .hidesDock()
        .sensoryFeedback(.error, trigger: editor.hasConflict) { _, conflict in conflict }
        .sensoryFeedback(.error, trigger: editor.errorMessage != nil) { _, failed in failed }
        .sensoryFeedback(.error, trigger: coverError != nil) { _, failed in failed }
        .overlay {
            if editor.isLoading {
                ProgressView("Loading recipe")
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .navigationBarBackButtonHidden(true)
        .interactiveDismissDisabled(editor.isDirty || (mealRecipe != nil && editor.isSaving))
        .confirmationDialog(
            exitTitle,
            isPresented: $showsExitConfirmation,
            titleVisibility: .visible
        ) {
            Button(exitSaveTitle) { submit(as: exitStatus) }
            Button("Discard changes", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text(exitMessage)
        }
        .uniConfirm(
            isPresented: $showsRemoveCoverConfirmation,
            title: "Remove cover image?",
            message: "The current cover will be removed when you publish or save changes.",
            choice: .destructive("Remove") { performEdit { editor.removeCover() } }
        )
        .uniPanel(item: $amountTarget, title: { _ in nil }) { target, dismiss in
            if let binding = ingredientBinding(id: target.id) {
                IngredientAmountPanel(ingredient: binding, dismiss: dismiss)
            }
        }
        .uniPanel(item: $ingredientTarget, title: { _ in "Link ingredient" }) { target, dismiss in
            IngredientLinkPanel(ingredients: editor.ingredients) { ingredient in
                dismiss()
                link(ingredient, to: target)
            }
        }
        .sheet(item: $timerTarget) { target in
            TimerDurationPicker(selectedText: selectedText(for: target)) { duration in
                addTimer(duration, to: target)
            }
            .presentationDetents([.medium, .large])
        }
        .overlay {
            ZStack(alignment: .bottom) {
                if activeInstructionID != nil {
                    UniActionDock(actions: annotationActions)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    UniPageDock(
                        selection: pageSelection,
                        options: RecipeEditorPage.allCases,
                        title: \.title
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(.bottom, UniSpace.s2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .ignoresSafeArea(activeInstructionID == nil ? .keyboard : [], edges: .bottom)
            .clipped()
        }
        .animation(UniMotion.liquid, value: activeInstructionID)
        .task { await editor.load(using: store) }
        .onChange(of: selectedPhoto) { _, item in
            guard let item else { return }
            Task { await loadCover(from: item) }
        }
        .onChange(of: focusedField) { oldValue, newValue in
            focusChanged(from: oldValue, to: newValue)
        }
        .onChange(of: amountTarget) { oldValue, newValue in
            if oldValue != nil, newValue == nil { commitFocusedEdit() }
        }
        .onChange(of: page) { oldValue, newValue in
            if oldValue == .instructions, newValue != .instructions {
                finishFocusedEdit()
            }
        }
    }

    private var pageSelection: Binding<RecipeEditorPage> {
        Binding(
            get: { page },
            set: move(to:)
        )
    }

    private func editorPager(width: CGFloat) -> some View {
        let stride = width + UniSpace.s4
        return HStack(spacing: UniSpace.s4) {
            coverPage.frame(width: width)
            ingredientsPage.frame(width: width)
            instructionsPage.frame(width: width)
        }
        .frame(
            width: width * CGFloat(RecipeEditorPage.allCases.count)
                + UniSpace.s4 * CGFloat(RecipeEditorPage.allCases.count - 1),
            alignment: .leading
        )
        .offset(x: -CGFloat(page.rawValue) * stride)
        .contentShape(Rectangle())
    }

    private func move(to newPage: RecipeEditorPage) {
        guard newPage != page else { return }
        withAnimation(UniMotion.glide) { page = newPage }
    }

    private var coverPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                coverSection

                VStack(alignment: .leading, spacing: UniSpace.s6) {
                    coverFeedback
                    importSummary
                    feedback(on: .cover)
                    recipeFields
                    notesSection
                    tagsSection
                }
                .padding(UniSpace.s4)
            }
            .background(pageDismissBackground)
        }
        .scrollDismissesKeyboard(.interactively)
        .contentMargins(.bottom, editorDockClearance, for: .scrollContent)
        .accessibilityIdentifier("recipe-cover-page")
    }

    private var ingredientsPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UniSpace.s4) {
                editorHeading("Ingredients", manages: managesIngredients) {
                    withAnimation(UniMotion.liquid) {
                        managesIngredients.toggle()
                    }
                }
                .accessibilityIdentifier("recipe-manage-ingredients")
                feedback(on: .ingredients)
                ingredientsEditor
            }
            .padding(.horizontal, UniSpace.s4)
            .padding(.top, editorPageTopInset)
            .padding(.bottom, UniSpace.s6)
            .background(pageDismissBackground)
        }
        .scrollDismissesKeyboard(.interactively)
        .contentMargins(.bottom, editorDockClearance, for: .scrollContent)
    }

    private var instructionsPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UniSpace.s4) {
                editorHeading("Instructions", manages: managesInstructions) {
                    if !managesInstructions {
                        finishFocusedEdit()
                    }
                    withAnimation(UniMotion.liquid) {
                        managesInstructions.toggle()
                    }
                }
                .accessibilityIdentifier("recipe-manage-instructions")
                feedback(on: .instructions)
                instructionsEditor
            }
            .padding(.horizontal, UniSpace.s4)
            .padding(.top, editorPageTopInset)
            .padding(.bottom, UniSpace.s6)
            .background(pageDismissBackground)
        }
        .scrollDismissesKeyboard(.interactively)
        .contentMargins(.bottom, editorDockClearance, for: .scrollContent)
    }

    private var editorPageTopInset: CGFloat {
        editorChromeTop
            + UniFloatingButtonMetrics.size
            + UniSpace.s6
    }

    private var editorHeadingPinnedTop: CGFloat {
        editorChromeTop + UniFloatingButtonMetrics.size + UniSpace.s4
    }

    private func editorHeading(
        _ title: String,
        manages: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let pinnedTop = editorHeadingPinnedTop
        return HStack(spacing: UniSpace.s3) {
            Text(title)
                .uniText(UniFont.section)
            Spacer()
            UniFloatingButton(
                manages ? "Finish rearranging \(title.lowercased())" : "Rearrange \(title.lowercased())",
                systemImage: "line.3.horizontal",
                filled: manages,
                action: action
            )
        }
        .background(alignment: .bottom) {
            UniColor.canvas
                .frame(height: editorPageTopInset + UniFloatingButtonMetrics.size)
                .allowsHitTesting(false)
        }
        .padding(.bottom, 2)
        .visualEffect { content, geometry in
            let minY = geometry.frame(in: .global).minY
            return content.offset(y: max(0, pinnedTop - minY))
        }
        .zIndex(1)
    }

    private var editorChromeTop: CGFloat {
        RecipeDetailMetrics.heroTop + RecipeDetailMetrics.chromeInset
    }

    private var editorDockClearance: CGFloat { 72 }

    private var pageDismissBackground: some View {
        UniColor.canvas
            .contentShape(Rectangle())
            .onTapGesture(perform: dismissInput)
    }

    private var coverSection: some View {
        let hasCover = editor.pendingCoverData != nil || editor.showsSavedCover

        return ZStack(alignment: .bottomTrailing) {
            coverPreview
        }
        .overlay(alignment: .bottomTrailing) {
            VStack(spacing: UniSpace.s2) {
                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                    EditorFloatingIcon(systemImage: "pencil")
                }
                .accessibilityLabel(hasCover ? "Replace cover" : "Choose cover")
                .accessibilityIdentifier("recipe-choose-cover")

                if hasCover {
                    Button {
                        showsRemoveCoverConfirmation = true
                    } label: {
                        EditorFloatingIcon(systemImage: "trash", tint: UniColor.destructive)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove cover")
                    .accessibilityIdentifier("recipe-remove-cover")
                }
            }
            .padding(UniFloatingButtonMetrics.inset)
        }
        .containerRelativeFrame(.horizontal) { length, _ in
            GalleryLayoutMetrics.contentWidth(for: length)
        }
        .fixedSize(horizontal: false, vertical: true)
        .clipShape(RoundedRectangle(cornerRadius: UniRadius.lg))
        .scaleEffect(coverBloomed || reduceMotion ? 1 : 0.6)
        .opacity(coverBloomed ? 1 : 0)
        .onAppear { if isRaised { bloomCover() } }
        .onChange(of: isRaised) { _, raised in if raised { bloomCover() } }
        .padding(.horizontal, GalleryLayoutMetrics.bezel)
        .padding(.top, RecipeDetailMetrics.heroTop)
        .padding(.bottom, UniSpace.s3)
    }

    private func bloomCover() {
        guard !coverBloomed else { return }
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.55, bounce: 0.3).delay(0.4)) {
            coverBloomed = true
        }
    }

    @ViewBuilder
    private var coverPreview: some View {
        if let data = editor.pendingCoverData, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .accessibilityLabel("New cover image")
        } else {
            RecipeCoverImage(
                path: editor.showsSavedCover ? editor.coverPath : nil,
                refreshID: editor.recipeID.map(store.coverRefreshID(for:)) ?? Self.placeholderCoverID,
                contentMode: .fit,
                placeholderTitle: editor.title
            )
        }
    }

    private static let placeholderCoverID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    @ViewBuilder
    private var coverFeedback: some View {
        if let coverError {
            Text(coverError)
                .uniText(UniFont.bodySmall)
                .foregroundStyle(UniColor.destructive)
        } else if editor.pendingCoverData != nil || editor.removesSavedCover {
            Text("The cover changes when you publish or leave and save.")
                .uniText(UniFont.bodySmall)
                .foregroundStyle(UniColor.ink3)
        }
    }

    private func loadCover(from item: PhotosPickerItem) async {
        defer { selectedPhoto = nil }
        coverError = nil
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw CoverError.notImage
            }
            let cover = try CoverUpload.prepare(data: data, contentTypes: item.supportedContentTypes)
            performEdit { editor.chooseCover(cover) }
        } catch {
            coverError = error.localizedDescription
        }
    }

    @ViewBuilder
    private var importSummary: some View {
        if showsImportSummary {
            VStack(alignment: .leading, spacing: UniSpace.s2) {
                Text("Imported recipe")
                    .uniText(UniFont.title2)
                if let url = URL(string: editor.sourceURL) {
                    Link(destination: url) {
                        Text(editor.sourceName ?? editor.sourceURL)
                            .uniText(UniFont.body)
                    }
                }

                if !importWarnings.isEmpty {
                    VStack(alignment: .leading, spacing: UniSpace.s1) {
                        Text("Some details were not found")
                            .uniText(UniFont.label)
                        Text(importWarnings.joined(separator: ", "))
                            .uniText(UniFont.bodySmall)
                    }
                    .foregroundStyle(UniColor.active)
                }
            }
            .padding(UniSpace.s4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.md))
        }
    }

    /// The pager retains every page, but only the current one should expose
    /// the shared message and conflict recovery action.
    @ViewBuilder
    private func feedback(on feedbackPage: RecipeEditorPage) -> some View {
        if page == feedbackPage { feedback }
    }

    @ViewBuilder
    private var feedback: some View {
        if editor.hasConflict {
            VStack(alignment: .leading, spacing: UniSpace.s2) {
                Text("Save conflict")
                    .uniText(UniFont.title2)
                Text("This recipe changed elsewhere. Your edits are still here.")
                    .uniText(UniFont.bodySmall)
                    .foregroundStyle(UniColor.destructive)
                UniTextButton("Reload", tint: UniColor.destructive) {
                    Task { await editor.reload(using: store) }
                }
                .accessibilityIdentifier("recipe-reload")
            }
            .padding(UniSpace.s4)
            .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.md))
        } else if let errorMessage = editor.errorMessage {
            Text(errorMessage)
                .uniText(UniFont.bodySmall)
                .foregroundStyle(UniColor.destructive)
                .padding(UniSpace.s4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.md))
        }
    }

    private var recipeFields: some View {
        @Bindable var editor = editor

        return VStack(alignment: .leading, spacing: UniSpace.s4) {
            EditorInputField(
                placeholder: "Recipe title",
                text: $editor.title,
                field: .title,
                focus: $focusedField,
                font: UniFont.section.font,
                isInvalid: editor.missingFields.contains("title"),
                style: .heading
            )
            .accessibilityIdentifier("recipe-title")

            if showsSourceURLField {
                VStack(alignment: .leading, spacing: UniSpace.s1) {
                    Text("Source URL")
                        .uniText(UniFont.label)
                        .foregroundStyle(UniColor.ink3)
                    EditorInputField(
                        placeholder: "https://example.com/recipe",
                        text: $editor.sourceURL,
                        field: .source,
                        focus: $focusedField,
                        font: UniFont.body.font
                    )
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .accessibilityIdentifier("recipe-source-url")
                }
            }

            if editor.missingFields.contains("title") {
                Text("Add a title before publishing.")
                    .uniText(UniFont.bodySmall)
                    .foregroundStyle(UniColor.destructive)
            }

        }
    }

    private var notesSection: some View {
        @Bindable var editor = editor

        return VStack(alignment: .leading, spacing: UniSpace.s2) {
            Text("Notes")
                .uniText(UniFont.title2)
            TextEditor(text: $editor.notes)
                .font(UniFont.body.font)
                .foregroundStyle(UniColor.ink1)
                .scrollContentBackground(.hidden)
                .focused($focusedField, equals: .notes)
                .frame(minHeight: 110)
                .padding(UniSpace.s3)
                .overlay {
                    RoundedRectangle(cornerRadius: UniRadius.md)
                        .strokeBorder(
                            focusedField == .notes ? UniColor.selected : UniColor.hairlineStrong,
                            lineWidth: focusedField == .notes ? 2 : 1
                        )
                }
                .accessibilityIdentifier("recipe-notes")
        }
    }

    private var tagsSection: some View {
        @Bindable var editor = editor

        return VStack(alignment: .leading, spacing: UniSpace.s2) {
            VStack(alignment: .leading, spacing: UniSpace.s1) {
                Text("Tags")
                    .uniText(UniFont.title2)
                Text("Make it easy to find your recipe!")
                    .uniText(UniFont.meta)
                    .foregroundStyle(UniColor.ink3)
            }

            if !editor.tags.isEmpty {
                TagFlowLayout {
                    ForEach(editor.tags, id: \.self) { tag in
                        HStack(spacing: 2) {
                            Text(tag)
                                .uniText(UniFont.meta)
                            Button {
                                performTagEdit { editor.removeTag(tag) }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .semibold))
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove tag \(tag)")
                        }
                        .padding(.leading, UniSpace.s2)
                        .frame(minHeight: 44)
                        .background(UniColor.surfaceWarm2, in: Capsule())
                    }
                }
            }

            HStack(spacing: UniSpace.s2) {
                TextField("Add tag", text: $editor.tagInput)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .focused($focusedField, equals: .tag)
                    .onSubmit { performTagEdit { editor.addTag() } }
                    .accessibilityIdentifier("recipe-tag-input")

                Button {
                    performTagEdit { editor.addTag() }
                } label: {
                    Image(systemName: "plus")
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add tag")
            }
            .padding(.horizontal, UniSpace.s3)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
            .simultaneousGesture(
                TapGesture().onEnded { focusedField = .tag }
            )
            .overlay {
                RoundedRectangle(cornerRadius: UniRadius.md)
                    .strokeBorder(
                        focusedField == .tag ? UniColor.selected : UniColor.hairlineStrong,
                        lineWidth: focusedField == .tag ? 2 : 1
                    )
            }

            if let message = editor.tagErrorMessage {
                Text(message)
                    .uniText(UniFont.bodySmall)
                    .foregroundStyle(UniColor.destructive)
            }

            if !tagSuggestions.isEmpty {
                TagFlowLayout {
                    ForEach(tagSuggestions, id: \.self) { suggestion in
                        Button {
                            performTagEdit { editor.addTag(suggestion) }
                        } label: {
                            Text(suggestion)
                        }
                        .buttonStyle(.plain)
                        .uniText(UniFont.meta)
                        .padding(.horizontal, UniSpace.s2)
                        .frame(minHeight: 44)
                        .background(UniColor.surfaceWarm2, in: Capsule())
                        .accessibilityLabel("Add tag \(suggestion)")
                    }
                }
            }
        }
    }

    private var tagSuggestions: [String] {
        store.tagSuggestions(matching: editor.tagInput, excluding: editor.tags)
    }

    private var ingredientsEditor: some View {
        @Bindable var editor = editor

        return VStack(alignment: .leading, spacing: UniSpace.s3) {
            if !editor.ingredients.isEmpty {
                VStack(spacing: UniSpace.s2) {
                    ForEach(Array(editor.ingredients.enumerated()), id: \.element.id) { index, ingredient in
                        IngredientEditorRow(
                            ingredient: $editor.ingredients[index],
                            focus: $focusedField,
                            isInvalid: editor.missingFields.contains("ingredients")
                                && ingredient.text.nilIfBlank == nil,
                            showsControls: managesIngredients,
                            editsAmount: amountTarget?.id == ingredient.id,
                            editAmount: { openAmountEditor(for: ingredient.id) },
                            remove: { performEdit { editor.removeIngredients(atOffsets: [index]) } },
                            draggedID: $draggedIngredientID,
                            beginDrag: { beginIngredientDrag(ingredient.id) },
                            move: moveIngredient,
                            endDrag: endIngredientDrag
                        )
                    }
                }
            }

            EditorAddRow("Add ingredient") {
                let ingredient = RecipeEditorViewModel.EditableIngredient()
                performEdit { editor.ingredients.append(ingredient) }
                Task { @MainActor in
                    await Task.yield()
                    focusedField = .ingredient(ingredient.id, .name)
                }
            }
            .accessibilityIdentifier("recipe-add-ingredient")

            if editor.missingFields.contains("ingredients"),
               editor.ingredients.isEmpty || editor.ingredients.contains(where: { $0.text.nilIfBlank == nil }) {
                Text("Add a name for every ingredient before publishing.")
                    .uniText(UniFont.bodySmall)
                    .foregroundStyle(UniColor.destructive)
            }
        }
    }

    private var instructionsEditor: some View {
        @Bindable var editor = editor

        return VStack(alignment: .leading, spacing: UniSpace.s3) {
            ForEach(Array(editor.instructions.enumerated()), id: \.element.id) { index, instruction in
                InstructionEditorRow(
                    number: index + 1,
                    instruction: $editor.instructions[index],
                    showsControls: managesInstructions,
                    isEditing: activeInstructionID == instruction.id,
                    isInvalid: editor.missingFields.contains("instructions")
                        && instruction.text.nilIfBlank == nil,
                    editingBegan: { beginInstructionEdit(instruction.id) },
                    editingEnded: endFocusedEdit,
                    selectionChanged: { instructionSelections[instruction.id] = $0 },
                    annotationEdit: performInstructionEdit,
                    remove: { performEdit { editor.instructions.remove(at: index) } },
                    draggedID: $draggedInstructionID,
                    beginDrag: { beginInstructionDrag(instruction.id) },
                    move: moveInstruction,
                    endDrag: endInstructionDrag
                )
            }

            EditorAddRow("Add instruction") {
                performEdit { editor.instructions.append(.init()) }
            }
            .accessibilityIdentifier("recipe-add-instruction")

            if editor.missingFields.contains("instructions"),
               editor.instructions.isEmpty || editor.instructions.contains(where: { $0.text.nilIfBlank == nil }) {
                Text("Add text for every instruction before publishing.")
                    .uniText(UniFont.bodySmall)
                    .foregroundStyle(UniColor.destructive)
            }
            if let summary = editor.autoAnnotateSummary {
                Text(summary)
                    .uniText(UniFont.bodySmall)
                    .foregroundStyle(UniColor.ink3)
            }
        }
    }

    private var topControls: some View {
        HStack(spacing: UniSpace.s2) {
            UniFloatingButton("Close", systemImage: "xmark", action: close)
                .disabled(mealRecipe != nil && editor.isSaving)
                .accessibilityIdentifier("recipe-close")

            Spacer()

            UniFloatingButton("Undo", systemImage: "arrow.uturn.backward", action: undo)
                .disabled(undoStates.isEmpty)
                .accessibilityIdentifier("recipe-undo")

            UniFloatingButton("Redo", systemImage: "arrow.uturn.forward", action: redo)
                .disabled(redoStates.isEmpty)
                .accessibilityIdentifier("recipe-redo")

            UniFloatingTextButton(
                primaryActionTitle,
                tint: UniColor.selected,
                filled: true,
                widestTitle: mealRecipe == nil ? "Publish" : "Save Recipe"
            ) {
                submit(as: .published)
            }
            .disabled(editor.isSaving || editor.isLoading)
            .accessibilityIdentifier("recipe-publish")
        }
        .padding(.horizontal, GalleryLayoutMetrics.bezel + RecipeDetailMetrics.chromeInset)
        .padding(.top, editorChromeTop)
    }

    private var primaryActionTitle: String {
        if mealRecipe != nil { return "Save Recipe" }
        return editor.status == .published ? "Update" : "Publish"
    }

    private var activeInstructionID: UUID? {
        activeInstructionEditorID
    }

    private var annotationActions: [UniDockAction] {
        guard let instructionID = activeInstructionID,
              editor.instructions.contains(where: { $0.id == instructionID })
        else { return [] }
        let selection = instructionSelections[instructionID] ?? NSRange(location: 0, length: 0)
        let target = InstructionActionTarget(instructionID: instructionID, selection: selection)
        return [
            UniDockAction(
                title: "Auto",
                systemImage: "wand.and.stars",
                isEnabled: !editor.isAnnotating
            ) { autoAnnotate(resuming: instructionID) },
            UniDockAction(
                title: "Ingredient",
                systemImage: "carrot.fill",
                isEnabled: !editor.ingredients.isEmpty
            ) { ingredientTarget = target },
            UniDockAction(title: "Timer", systemImage: "timer") { startTimerAction(target) },
        ]
    }

    private var exitStatus: RecipeStatus {
        editor.status == .published ? .published : .draft
    }

    private var exitTitle: String {
        editor.status == .published ? "Save changes?" : "Keep this draft?"
    }

    private var exitSaveTitle: String {
        editor.status == .published ? "Save changes" : "Save draft"
    }

    private var exitMessage: String {
        if editor.status == .published {
            return "Saving keeps this recipe published."
        }
        return "Drafts appear only in Drafts, not in your main recipe collection."
    }

    private func focusChanged(from oldValue: RecipeEditorField?, to newValue: RecipeEditorField?) {
        if oldValue != nil {
            commitFocusedEdit()
        }
        if newValue != nil {
            focusedEditStart = editor.editState
        }
    }

    private func beginInstructionEdit(_ id: UUID) {
        let field = RecipeEditorField.instruction(id)
        if focusedField != field {
            finishFocusedEdit()
            focusedField = field
            focusedEditStart = editor.editState
        }
        activeInstructionEditorID = id
    }

    private func endFocusedEdit() {
        finishFocusedEdit()
    }

    private func finishFocusedEdit() {
        commitFocusedEdit()
        activeInstructionEditorID = nil
        focusedField = nil
    }

    private func dismissInput() {
        finishFocusedEdit()
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
    }

    private func commitFocusedEdit() {
        guard let start = focusedEditStart else { return }
        focusedEditStart = nil
        recordUndo(start)
    }

    private func performEdit(_ edit: () -> Void) {
        finishFocusedEdit()
        let before = editor.editState
        edit()
        recordUndo(before)
    }

    private func performTagEdit(_ edit: () -> Void) {
        let keepsFocus = focusedField == .tag
        commitFocusedEdit()
        let before = editor.editState
        edit()
        recordUndo(before)
        if keepsFocus {
            focusedField = .tag
            focusedEditStart = editor.editState
        }
    }

    private func performInstructionEdit(_ edit: () -> Void) {
        commitFocusedEdit()
        let before = editor.editState
        edit()
        recordUndo(before)
        if activeInstructionID != nil {
            focusedEditStart = editor.editState
        }
    }

    private func recordUndo(_ state: RecipeEditorViewModel.EditState) {
        guard state != editor.editState else { return }
        undoStates.append(state)
        redoStates.removeAll()
    }

    private func undo() {
        finishFocusedEdit()
        guard let state = undoStates.popLast() else { return }
        redoStates.append(editor.editState)
        editor.restore(state)
    }

    private func redo() {
        finishFocusedEdit()
        guard let state = redoStates.popLast() else { return }
        undoStates.append(editor.editState)
        editor.restore(state)
    }

    private func beginIngredientDrag(_ id: UUID) {
        endIngredientDrag()
        finishFocusedEdit()
        ingredientDragStart = editor.editState
        draggedIngredientID = id
    }

    private func moveIngredient(_ sourceID: UUID, to targetID: UUID) {
        withAnimation(UniMotion.liquid) {
            move(sourceID, to: targetID, in: &editor.ingredients)
        }
    }

    private func endIngredientDrag() {
        if let start = ingredientDragStart {
            recordUndo(start)
        }
        ingredientDragStart = nil
        draggedIngredientID = nil
    }

    private func beginInstructionDrag(_ id: UUID) {
        endInstructionDrag()
        finishFocusedEdit()
        instructionDragStart = editor.editState
        draggedInstructionID = id
    }

    private func moveInstruction(_ sourceID: UUID, to targetID: UUID) {
        withAnimation(UniMotion.liquid) {
            move(sourceID, to: targetID, in: &editor.instructions)
        }
    }

    private func endInstructionDrag() {
        if let start = instructionDragStart {
            recordUndo(start)
        }
        instructionDragStart = nil
        draggedInstructionID = nil
    }

    private func move<Item: Identifiable>(_ sourceID: UUID, to targetID: UUID, in items: inout [Item])
    where Item.ID == UUID {
        guard let source = items.firstIndex(where: { $0.id == sourceID }),
              let target = items.firstIndex(where: { $0.id == targetID })
        else { return }
        let item = items.remove(at: source)
        items.insert(item, at: min(target, items.endIndex))
    }

    private func openAmountEditor(for ingredientID: UUID) {
        finishFocusedEdit()
        focusedEditStart = editor.editState
        amountTarget = IngredientAmountTarget(id: ingredientID)
    }

    private func ingredientBinding(id: UUID) -> Binding<RecipeEditorViewModel.EditableIngredient>? {
        guard editor.ingredients.contains(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { editor.ingredients.first(where: { $0.id == id }) ?? .init() },
            set: { value in
                guard let index = editor.ingredients.firstIndex(where: { $0.id == id }) else { return }
                editor.ingredients[index] = value
            }
        )
    }

    private func selectedText(for target: InstructionActionTarget) -> String? {
        guard let instruction = editor.instructions.first(where: { $0.id == target.instructionID }) else { return nil }
        let text = instruction.text as NSString
        guard target.selection.length > 0, NSMaxRange(target.selection) <= text.length else { return nil }
        return text.substring(with: target.selection)
    }

    private func link(_ ingredient: RecipeEditorViewModel.EditableIngredient, to target: InstructionActionTarget) {
        performEdit {
            guard let index = editor.instructions.firstIndex(where: { $0.id == target.instructionID }) else { return }
            editor.instructions[index].link(
                ingredientID: ingredient.id,
                name: ingredient.text,
                selection: target.selection
            )
        }
    }

    private func startTimerAction(_ target: InstructionActionTarget) {
        guard let index = editor.instructions.firstIndex(where: { $0.id == target.instructionID }) else { return }
        if let duration = editor.instructions[index].duration(in: target.selection) {
            performInstructionEdit {
                editor.instructions[index].addTimer(duration, selection: target.selection)
            }
        } else {
            timerTarget = target
        }
    }

    private func addTimer(_ duration: TimerDuration, to target: InstructionActionTarget) {
        performEdit {
            guard let index = editor.instructions.firstIndex(where: { $0.id == target.instructionID }) else { return }
            editor.instructions[index].addTimer(duration, selection: target.selection)
        }
    }

    private func removeAnnotations(from target: InstructionActionTarget) {
        performInstructionEdit {
            guard let index = editor.instructions.firstIndex(where: { $0.id == target.instructionID }) else { return }
            editor.instructions[index].removeAnnotations(touching: target.selection)
        }
    }

    private func autoAnnotate(resuming instructionID: UUID? = nil) {
        finishFocusedEdit()
        let before = editor.editState
        Task {
            await editor.autoAnnotate(using: store, undoManager: nil)
            recordUndo(before)
            if let instructionID {
                beginInstructionEdit(instructionID)
            }
        }
    }

    /// Leaving with unsaved work asks first. A save that hits a conflict
    /// keeps the editor open, so typed text survives to the conflict sheet.
    private func close() {
        finishFocusedEdit()
        if editor.isDirty {
            showsExitConfirmation = true
        } else {
            dismiss()
        }
    }

    private func submit(as status: RecipeStatus) {
        finishFocusedEdit()
        Task {
            guard await editor.confirmCurrentRecipe(using: store) else { return }
            if await editor.save(using: store, status: status) {
                if status == .published, let id = editor.recipeID { mealRecipe?.saved(id) }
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
    let tags: [String]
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
        tags = recipe.tags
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
    @Binding var ingredient: RecipeEditorViewModel.EditableIngredient
    let focus: FocusState<RecipeEditorField?>.Binding
    let isInvalid: Bool
    let showsControls: Bool
    let editsAmount: Bool
    let editAmount: () -> Void
    let remove: () -> Void
    @Binding var draggedID: UUID?
    let beginDrag: () -> Void
    let move: (UUID, UUID) -> Void
    let endDrag: () -> Void
    @State private var isDropTarget = false

    var body: some View {
        ZStack {
            ingredientFields

            HStack(spacing: 0) {
                EditorDragHandle(
                    id: ingredient.id,
                    previewTitle: ingredient.text.isEmpty ? "Ingredient" : ingredient.text,
                    beginDrag: beginDrag
                )
                .opacity(showsControls ? 1 : 0)
                .allowsHitTesting(showsControls)
                .accessibilityHidden(!showsControls)

                Spacer()

                EditorRemoveButton(action: remove)
                    .opacity(showsControls ? 1 : 0)
                    .allowsHitTesting(showsControls)
                    .accessibilityHidden(!showsControls)
            }
        }
        .frame(minHeight: 72)
        .background(isDropTarget ? UniColor.selectionHighlight : .clear)
        .opacity(draggedID == ingredient.id ? 0.45 : 1)
        .onDrop(
            of: [.recipeEditorRow],
            delegate: EditorReorderDropDelegate(
                targetID: ingredient.id,
                draggedID: $draggedID,
                isTargeted: $isDropTarget,
                move: move,
                finish: endDrag
            )
        )
    }

    private var ingredientFields: some View {
        HStack(spacing: 0) {
            EditorInputField(
                placeholder: "Ingredient name",
                text: $ingredient.text,
                field: .ingredient(ingredient.id, .name),
                focus: focus,
                font: UniFont.body.font,
                axis: .vertical,
                style: .embedded
            )
            .padding(.leading, controlGutter)
            .lineLimit(1...3)
            .accessibilityIdentifier("recipe-ingredient-\(ingredient.id)")

            Button(action: editAmount) {
                Text(amountLabel)
                    .uniText(UniFont.label)
                    .foregroundStyle(ingredient.quantity.isEmpty ? UniColor.ink3 : UniColor.ink1)
                    .lineLimit(1)
                    .padding(.horizontal, UniSpace.s3)
                    .frame(minWidth: 96, alignment: .trailing)
                    .frame(minHeight: 64, alignment: .trailing)
                    .padding(.trailing, controlGutter)
                    .background(
                        editsAmount ? UniColor.selected.opacity(0.16) : .clear,
                        in: RoundedRectangle(cornerRadius: UniRadius.md)
                    )
            }
            .buttonStyle(.plain)
            .contentShape(Rectangle())
            .accessibilityLabel(amountAccessibilityLabel)
        }
        .overlay {
            RoundedRectangle(cornerRadius: UniRadius.md)
                .strokeBorder(fieldOutline, lineWidth: ingredientNameIsFocused || isInvalid ? 2 : 1)
        }
    }

    private var amountLabel: String {
        let amount = [ingredient.quantity, ingredient.unit]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return amount.isEmpty ? "Amount" : amount
    }
    private var controlGutter: CGFloat { 40 }
    private var ingredientNameIsFocused: Bool {
        focus.wrappedValue == .ingredient(ingredient.id, .name)
    }
    private var fieldOutline: Color {
        if isInvalid { return UniColor.destructive }
        return ingredientNameIsFocused ? UniColor.selected : UniColor.hairlineStrong
    }
    private var amountAccessibilityLabel: String {
        let amount = ingredient.quantity.isEmpty ? "No amount" : ingredient.quantity
        let unit = ingredient.unit.isEmpty ? "no unit" : ingredient.unit
        return "Edit amount and unit, \(amount), \(unit)"
    }
}

private struct InstructionEditorRow: View {
    let number: Int
    @Binding var instruction: RecipeEditorViewModel.EditableInstruction
    let showsControls: Bool
    let isEditing: Bool
    let isInvalid: Bool
    let editingBegan: () -> Void
    let editingEnded: () -> Void
    let selectionChanged: (NSRange) -> Void
    let annotationEdit: (() -> Void) -> Void
    let remove: () -> Void
    @Binding var draggedID: UUID?
    let beginDrag: () -> Void
    let move: (UUID, UUID) -> Void
    let endDrag: () -> Void
    @State private var isDropTarget = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                Text("Step \(number)")
                    .uniText(UniFont.overline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, controlGutter)

                HStack(spacing: 0) {
                    EditorDragHandle(
                        id: instruction.id,
                        previewTitle: "Step \(number)",
                        beginDrag: beginDrag
                    )
                    .opacity(showsControls ? 1 : 0)
                    .allowsHitTesting(showsControls)
                    .accessibilityHidden(!showsControls)

                    Spacer()

                    EditorRemoveButton(action: remove)
                        .opacity(showsControls ? 1 : 0)
                        .allowsHitTesting(showsControls)
                        .accessibilityHidden(!showsControls)
                }
            }
            .frame(minHeight: 48)
            .background(isDropTarget ? UniColor.selectionHighlight : UniColor.surfaceWarm)

            Rectangle()
                .fill(UniColor.hairlineStrong)
                .frame(height: 1)

            instructionField
        }
        .frame(minHeight: 116, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))
        .overlay {
            RoundedRectangle(cornerRadius: UniRadius.md)
                .strokeBorder(
                    isInvalid ? UniColor.destructive : isEditing ? UniColor.selected : UniColor.hairlineStrong,
                    lineWidth: isEditing || isInvalid ? 2 : 1
                )
        }
        .opacity(draggedID == instruction.id ? 0.45 : 1)
        .onDrop(
            of: [.recipeEditorRow],
            delegate: EditorReorderDropDelegate(
                targetID: instruction.id,
                draggedID: $draggedID,
                isTargeted: $isDropTarget,
                move: move,
                finish: endDrag
            )
        )
    }

    private var instructionField: some View {
        AnnotatedInstructionEditor(
            instruction: $instruction,
            editingBegan: editingBegan,
            editingEnded: editingEnded,
            selectionChanged: selectionChanged,
            annotationEdit: annotationEdit
        )
        .frame(minHeight: 52, alignment: .topLeading)
        .padding(UniSpace.s4)
        .allowsHitTesting(!showsControls)
        .overlay(alignment: .topLeading) {
            if instruction.text.isEmpty {
                Text("Instruction")
                    .foregroundStyle(.tertiary)
                    .padding(UniSpace.s4)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    private var controlGutter: CGFloat { 44 }
}

private struct IngredientAmountPanel: View {
    private enum Field {
        case quantity
        case unit
    }

    @Binding var ingredient: RecipeEditorViewModel.EditableIngredient
    let dismiss: () -> Void
    @FocusState private var focusedField: Field?

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s4) {
            HStack(spacing: 0) {
                amountButton("Decrease amount", systemImage: "minus.circle.fill") {
                    adjustAmount(by: -1)
                }

                panelDivider

                TextField("Amount", text: $ingredient.quantity)
                    .font(UniFont.body.font)
                    .multilineTextAlignment(.center)
                    .keyboardType(.decimalPad)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .focused($focusedField, equals: .quantity)
                    .accessibilityIdentifier("recipe-ingredient-quantity-\(ingredient.id)")

                panelDivider

                amountButton("Increase amount", systemImage: "plus.circle.fill") {
                    adjustAmount(by: 1)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: UniRadius.md)
                    .strokeBorder(UniColor.hairlineStrong, lineWidth: 1)
            }

            TextField("Unit", text: $ingredient.unit)
                .font(UniFont.body.font)
                .padding(.horizontal, UniSpace.s3)
                .frame(minHeight: 48)
                .focused($focusedField, equals: .unit)
                .overlay {
                    RoundedRectangle(cornerRadius: UniRadius.md)
                        .strokeBorder(UniColor.hairlineStrong, lineWidth: 1)
                }
                .accessibilityIdentifier("recipe-ingredient-unit-\(ingredient.id)")

            UniWideButton("Done", tint: UniColor.selected, action: dismiss)
        }
        .padding(.horizontal, UniSpace.s5)
        .padding(.bottom, UniSpace.s4)
        .task { focusedField = .quantity }
    }

    private var panelDivider: some View {
        Rectangle()
            .fill(UniColor.hairlineStrong)
            .frame(width: 1)
            .padding(.vertical, UniSpace.s2)
    }

    private func amountButton(_ label: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(UniColor.action)
                .frame(width: 48, height: 48)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func adjustAmount(by change: Double) {
        let field = focusedField ?? .quantity
        numericAmount.wrappedValue = min(1_000, max(0, numericAmount.wrappedValue + change))
        focusedField = field
    }

    private var numericAmount: Binding<Double> {
        Binding(
            get: { Double(ingredient.quantity) ?? 0 },
            set: { value in
                ingredient.quantity = value.rounded() == value
                    ? String(Int(value))
                    : value.formatted(.number.precision(.fractionLength(0...2)))
            }
        )
    }
}

private struct IngredientLinkPanel: View {
    let ingredients: [RecipeEditorViewModel.EditableIngredient]
    let select: (RecipeEditorViewModel.EditableIngredient) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(ingredients.enumerated()), id: \.element.id) { index, ingredient in
                if index > 0 {
                    Rectangle().fill(UniColor.hairline).frame(height: 1)
                }
                Button { select(ingredient) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ingredient.text.isEmpty ? "Unnamed ingredient" : ingredient.text)
                            .uniText(UniFont.body)
                        let amount = [ingredient.quantity, ingredient.unit]
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }
                            .joined(separator: " ")
                        if !amount.isEmpty {
                            Text(amount)
                                .uniText(UniFont.meta)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                    .padding(.vertical, UniSpace.s2)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, UniSpace.s5)
        .padding(.bottom, UniSpace.s4)
    }
}

private enum EditorInputStyle {
    case heading
    case box
    case embedded
}

private struct EditorInputField: View {
    let placeholder: String
    @Binding var text: String
    let field: RecipeEditorField
    let focus: FocusState<RecipeEditorField?>.Binding
    let font: Font
    var isInvalid = false
    var axis: Axis = .horizontal
    var style = EditorInputStyle.box

    @ViewBuilder
    var body: some View {
        switch style {
        case .heading:
            input
                .padding(.bottom, UniSpace.s1)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(underlineColor)
                        .frame(height: focus.wrappedValue == field || isInvalid ? 2 : 1)
                }
        case .box:
            input
                .padding(.horizontal, UniSpace.s3)
                .frame(minHeight: 52)
                .overlay {
                    RoundedRectangle(cornerRadius: UniRadius.md)
                        .strokeBorder(boxOutline, lineWidth: focus.wrappedValue == field || isInvalid ? 2 : 1)
                }
        case .embedded:
            input
                .padding(.trailing, UniSpace.s3)
                .padding(.vertical, UniSpace.s3)
                .frame(minHeight: 64)
        }
    }

    private var input: some View {
        TextField(placeholder, text: $text, axis: axis)
            .font(font)
            .foregroundStyle(UniColor.ink1)
            .focused(focus, equals: field)
    }

    private var underlineColor: Color {
        if isInvalid { return UniColor.destructive }
        return focus.wrappedValue == field ? UniColor.selected : UniColor.hairlineStrong
    }

    private var boxOutline: Color {
        if isInvalid { return UniColor.destructive }
        return focus.wrappedValue == field ? UniColor.selected : UniColor.hairlineStrong
    }
}

private struct EditorDragHandle: View {
    let id: UUID
    let previewTitle: String
    let beginDrag: () -> Void

    var body: some View {
        Grid(horizontalSpacing: 3, verticalSpacing: 3) {
            ForEach(0..<3, id: \.self) { _ in
                GridRow {
                    Circle().frame(width: 3, height: 3)
                    Circle().frame(width: 3, height: 3)
                }
            }
        }
        .foregroundStyle(UniColor.ink3)
        .frame(width: 36, height: 44)
        .contentShape(Rectangle())
        .onDrag {
            beginDrag()
            return NSItemProvider(
                item: id.uuidString as NSString,
                typeIdentifier: UTType.recipeEditorRow.identifier
            )
        } preview: {
            EditorDragPreview(title: previewTitle)
        }
        .accessibilityLabel("Rearrange")
        .accessibilityHint("Drag to move the entire row")
        .accessibilityAddTraits(.isButton)
    }
}

private struct EditorRemoveButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "minus.circle.fill")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(UniColor.destructive)
                .frame(width: 36, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove")
    }
}

private struct EditorReorderDropDelegate: DropDelegate {
    let targetID: UUID
    @Binding var draggedID: UUID?
    @Binding var isTargeted: Bool
    let move: (UUID, UUID) -> Void
    let finish: () -> Void

    func dropEntered(info: DropInfo) {
        isTargeted = true
        guard let draggedID, draggedID != targetID else { return }
        move(draggedID, targetID)
    }

    func dropExited(info: DropInfo) {
        isTargeted = false
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        finish()
        return true
    }
}

private struct EditorDragPreview: View {
    let title: String

    var body: some View {
        HStack(spacing: UniSpace.s3) {
            Image(systemName: "line.3.horizontal.circle.fill")
                .foregroundStyle(UniColor.action)
            Text(title)
                .uniText(UniFont.label)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(UniSpace.s4)
        .frame(width: 240, alignment: .leading)
        .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.md))
        .uniShadow(.floatSmall)
    }
}

private struct EditorAddRow: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: UniSpace.s2) {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .semibold))
                Text(title)
                    .uniText(UniFont.label)
            }
            .foregroundStyle(UniColor.action)
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(RoundedRectangle(cornerRadius: UniRadius.md))
            .overlay {
                RoundedRectangle(cornerRadius: UniRadius.md)
                    .stroke(UniColor.hairlineStrong, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct EditorFloatingIcon: View {
    let systemImage: String
    var tint: Color = UniColor.action

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: UniFloatingButtonMetrics.cornerRadius)
        Image(systemName: systemImage)
            .font(.system(size: 17, weight: .semibold))
            .symbolVariant(.fill)
            .foregroundStyle(tint)
            .frame(width: UniFloatingButtonMetrics.size, height: UniFloatingButtonMetrics.size)
            .contentShape(shape)
            .uniGlass(in: shape)
            .uniShadow(.floatSmall)
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
