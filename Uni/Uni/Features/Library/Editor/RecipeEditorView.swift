import Observation
import SwiftUI

@MainActor
@Observable
final class RecipeEditorViewModel {
    struct EditableIngredient: Identifiable {
        let id = UUID()
        var text = ""
        var quantity = ""
        var unit = ""

        init() {}

        init(_ ingredient: Ingredient) {
            text = ingredient.text
            quantity = ingredient.quantity ?? ""
            unit = ingredient.unit ?? ""
        }
    }

    struct EditableInstruction: Identifiable {
        let id = UUID()
        var text = ""

        init() {}

        init(_ instruction: Instruction) {
            text = instruction.text
        }
    }

    private(set) var recipeID: UUID?
    private(set) var expectedVersion: Int?
    var title = ""
    var sourceURL = ""
    var notes = ""
    var ingredients: [EditableIngredient] = []
    var instructions: [EditableInstruction] = []
    private(set) var missingFields: Set<String> = []
    private(set) var hasConflict = false
    private(set) var isLoading = false
    private(set) var isSaving = false
    private(set) var errorMessage: String?

    private var sourceName: String?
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

    private func apply(_ recipe: Recipe) {
        recipeID = recipe.id
        expectedVersion = recipe.version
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

    private func writeValues(status: RecipeStatus) -> RecipeWrite {
        RecipeWrite(
            title: title,
            sourceURL: sourceURL.nilIfBlank,
            sourceName: sourceName,
            notes: notes.nilIfBlank,
            status: status,
            ingredients: ingredients.map {
                IngredientWrite(
                    text: $0.text,
                    quantity: $0.quantity.nilIfBlank,
                    unit: $0.unit.nilIfBlank
                )
            },
            instructions: instructions.map { InstructionWrite(text: $0.text) }
        )
    }
}

struct RecipeEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var editor: RecipeEditorViewModel

    let store: RecipeStore
    let onSaved: () -> Void

    init(
        store: RecipeStore,
        recipe: Recipe? = nil,
        onSaved: @escaping () -> Void = {}
    ) {
        self.store = store
        self.onSaved = onSaved
        _editor = State(initialValue: RecipeEditorViewModel(recipe: recipe))
    }

    var body: some View {
        @Bindable var editor = editor

        Form {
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
                        .foregroundStyle(.red)
                }
            }

            ingredientsSection
            instructionsSection

            Section {
                Group {
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(alignment: .leading) {
                            saveButton
                            publishButton
                        }
                    } else {
                        HStack {
                            saveButton
                            Spacer()
                            publishButton
                        }
                    }
                }
                .disabled(editor.isSaving || editor.isLoading)
            }
        }
        .navigationTitle(editor.recipeID == nil ? "New Recipe" : "Edit Recipe")
        .toolbar { EditButton() }
        .overlay {
            if editor.isLoading {
                ProgressView("Loading recipe")
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .task { await editor.load(using: store) }
    }

    private var saveButton: some View {
        Button("Save") {
            submit(as: .draft)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("recipe-save")
    }

    private var publishButton: some View {
        Button("Publish") {
            submit(as: .published)
        }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("recipe-publish")
    }

    @ViewBuilder
    private var feedback: some View {
        if editor.hasConflict {
            Section {
                Text("This recipe changed elsewhere. Your edits are still here.")
                    .foregroundStyle(.red)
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
                    .foregroundStyle(.red)
            }
        }
    }

    private var ingredientsSection: some View {
        Section {
            ForEach($editor.ingredients) { $ingredient in
                IngredientEditorRow(ingredient: $ingredient)
            }
            .onDelete { editor.ingredients.remove(atOffsets: $0) }
            .onMove { editor.ingredients.move(fromOffsets: $0, toOffset: $1) }

            Button("Add ingredient", systemImage: "plus") {
                editor.ingredients.append(.init())
            }
            .accessibilityIdentifier("recipe-add-ingredient")
        } header: {
            Text("Ingredients")
                .foregroundStyle(
                    editor.missingFields.contains("ingredients") ? Color.red : Color.primary
                )
        } footer: {
            if editor.missingFields.contains("ingredients") {
                Text("Add at least one ingredient before publishing.")
                    .foregroundStyle(.red)
            }
        }
    }

    private var instructionsSection: some View {
        Section {
            ForEach($editor.instructions) { $instruction in
                InstructionEditorRow(instruction: $instruction)
            }
            .onDelete { editor.instructions.remove(atOffsets: $0) }
            .onMove { editor.instructions.move(fromOffsets: $0, toOffset: $1) }

            Button("Add instruction", systemImage: "plus") {
                editor.instructions.append(.init())
            }
            .accessibilityIdentifier("recipe-add-instruction")
        } header: {
            Text("Instructions")
                .foregroundStyle(
                    editor.missingFields.contains("instructions") ? Color.red : Color.primary
                )
        } footer: {
            if editor.missingFields.contains("instructions") {
                Text("Add at least one instruction before publishing.")
                    .foregroundStyle(.red)
            }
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

private struct RecipeSnapshot: Equatable {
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
    let instructions: [String]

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
        instructions = recipe.instructions.map(\.text)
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
    }

    private var instructionField: some View {
        TextField("Instruction", text: $instruction.text, axis: .vertical)
            .lineLimit(2...5)
            .accessibilityIdentifier("recipe-instruction-\(instruction.id)")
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
                    .stroke(.red, lineWidth: 1)
            }
        } else {
            self
        }
    }
}
