import SwiftUI

struct RecipeDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var recipe: Recipe
    @State private var isLoading = true
    @State private var isDeleting = false
    @State private var showsDeleteConfirmation = false
    @State private var showsFolders = false
    @State private var errorMessage: String?

    let store: RecipeStore

    init(store: RecipeStore, recipe: Recipe) {
        self.store = store
        _recipe = State(initialValue: recipe)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                coverPlaceholder
                header
                folderChips
                ingredients
                instructions
                notes
            }
            .padding()
        }
        .navigationTitle("Recipe")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .overlay {
            if isLoading || isDeleting {
                ProgressView(isDeleting ? "Deleting recipe" : "Loading recipe")
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .task { await load() }
        .confirmationDialog(
            "Delete \(recipe.displayTitle)?",
            isPresented: $showsDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete Recipe", role: .destructive) {
                Task { await deleteRecipe() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This also deletes its ingredients and instructions. This cannot be undone.")
        }
        .sheet(isPresented: $showsFolders) {
            FolderAssignmentView(
                store: store,
                recipeID: recipe.id,
                selectedFolderIDs: recipe.folderIDs
            ) { recipe.folderIDs = Array($0) }
        }
        .alert("Couldn’t Delete Recipe", isPresented: showsError) {
            Button("Reload") { Task { await load() } }
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "The recipe could not be deleted.")
        }
    }

    private var coverPlaceholder: some View {
        RoundedRectangle(cornerRadius: 16)
            .fill(.quaternary)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                Image(systemName: "fork.knife")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel("Cover image placeholder")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(recipe.status == .draft ? "Draft" : "Published")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(statusColor.opacity(0.15), in: Capsule())
                .foregroundStyle(statusColor)

            Text(recipe.displayTitle)
                .font(.largeTitle.bold())

            if let sourceURL = recipe.sourceURL.flatMap(URL.init(string:)) {
                Link(destination: sourceURL) {
                    Label(sourceLabel(for: sourceURL), systemImage: "arrow.up.right.square")
                }
            }
        }
    }

    private var folderChips: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Folders")
                .font(.headline)
            if selectedFolders.isEmpty {
                folderChip("Unfiled")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(selectedFolders) { folder in
                            folderChip(folder.name)
                        }
                    }
                }
            }
        }
    }

    private var ingredients: some View {
        numberedSection("Ingredients", values: recipe.ingredients.map(ingredientText))
    }

    private var instructions: some View {
        numberedSection("Instructions", values: recipe.instructions.map(\.text))
    }

    @ViewBuilder
    private var notes: some View {
        if let notes = recipe.notes?.trimmingCharacters(in: .whitespacesAndNewlines),
           !notes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Notes")
                    .font(.title2.bold())
                Text(notes)
            }
        }
    }

    private func numberedSection(_ title: String, values: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title2.bold())

            if values.isEmpty {
                Text("None")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(index + 1)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, alignment: .trailing)
                        Text(value)
                    }
                }
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            NavigationLink {
                RecipeEditorView(store: store, recipe: recipe) {
                    Task { await load() }
                }
            } label: {
                Label("Edit recipe", systemImage: "pencil")
            }

            Button { showsFolders = true } label: {
                Label("Choose folders", systemImage: "folder")
            }

            Menu {
                Button("Add Cover Image") {}
                    .disabled(true)
            } label: {
                Label("Cover image options", systemImage: "photo")
            }

            Button(role: .destructive) {
                showsDeleteConfirmation = true
            } label: {
                Label("Delete recipe", systemImage: "trash")
            }
            .disabled(isDeleting)
        }
    }

    private var statusColor: Color {
        recipe.status == .draft ? .orange : .green
    }

    private var selectedFolders: [Folder] {
        store.folders.filter { recipe.folderIDs.contains($0.id) }
    }

    private func folderChip(_ name: String) -> some View {
        Label(name, systemImage: "folder")
            .font(.subheadline)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.quaternary, in: Capsule())
    }

    private var showsError: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    private func sourceLabel(for url: URL) -> String {
        recipe.sourceName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? url.host()
            ?? "View source"
    }

    private func ingredientText(_ ingredient: Ingredient) -> String {
        [ingredient.quantity, ingredient.unit, ingredient.text]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty }
            .joined(separator: " ")
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }

        do {
            recipe = try await store.recipe(id: recipe.id)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteRecipe() async {
        isDeleting = true
        errorMessage = nil
        defer { isDeleting = false }

        do {
            try await store.delete(recipe)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
