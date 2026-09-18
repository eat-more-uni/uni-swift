import Observation
import SwiftUI
import UIKit

nonisolated struct ImportedRecipe: Decodable, Equatable {
    let sourceURL: String
    let sourceName: String?
    let title: String?
    let ingredients: [String]
    let instructions: [String]
    let imageURL: String?
    let warnings: [String]

    init(
        sourceURL: String,
        sourceName: String?,
        title: String?,
        ingredients: [String],
        instructions: [String],
        imageURL: String?,
        warnings: [String]
    ) {
        self.sourceURL = sourceURL
        self.sourceName = sourceName
        self.title = title
        self.ingredients = ingredients
        self.instructions = instructions
        self.imageURL = imageURL
        self.warnings = warnings
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        sourceURL = try values.decode(String.self, forKey: .sourceURL)
        sourceName = try values.decodeIfPresent(String.self, forKey: .sourceName)
        title = try values.decodeIfPresent(String.self, forKey: .title)
        ingredients = try values.decodeIfPresent([String].self, forKey: .ingredients) ?? []
        instructions = try values.decodeIfPresent([String].self, forKey: .instructions) ?? []
        imageURL = try values.decodeIfPresent(String.self, forKey: .imageURL)
        warnings = try values.decodeIfPresent([String].self, forKey: .warnings) ?? []
    }

    var draft: RecipeWrite {
        RecipeWrite(
            title: title ?? "",
            sourceURL: sourceURL,
            sourceName: sourceName,
            notes: nil,
            status: .draft,
            ingredients: ingredients.map {
                IngredientWrite(text: $0, quantity: nil, unit: nil)
            },
            instructions: instructions.map(InstructionWrite.init)
        )
    }

    var warningMessages: [String] {
        warnings.map {
            switch $0 {
            case "missing_source_name": "Source name"
            case "missing_title": "Title"
            case "missing_ingredients": "Ingredients"
            case "missing_instructions": "Instructions"
            case "missing_image": "Image"
            case "missing_yield": "Yield"
            default: $0.replacingOccurrences(of: "_", with: " ").capitalized
            }
        }
    }

    private enum CodingKeys: String, CodingKey {
        case sourceURL = "source_url"
        case sourceName = "source_name"
        case title
        case ingredients
        case instructions
        case imageURL = "image_url"
        case warnings
    }
}

@MainActor
@Observable
final class RecipeImportViewModel {
    var url = ""
    private(set) var result: ImportedRecipe?
    private(set) var failure: ImportFailure?
    private(set) var isImporting = false
    private(set) var isSaving = false
    private(set) var saveErrorMessage: String?

    private var activeRequestID: UUID?

    func start(using store: RecipeStore) async {
        let requestURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !requestURL.isEmpty else { return }

        let requestID = UUID()
        activeRequestID = requestID
        result = nil
        failure = nil
        saveErrorMessage = nil
        isImporting = true

        do {
            let imported = try await store.importRecipe(from: requestURL)
            guard activeRequestID == requestID, !Task.isCancelled else { return }
            result = imported
        } catch {
            guard activeRequestID == requestID, !Task.isCancelled else { return }
            if case RecipeError.importFailed(let importFailure) = error {
                failure = importFailure
            } else {
                failure = ImportFailure(
                    code: "client_error",
                    message: error.localizedDescription
                )
            }
        }

        guard activeRequestID == requestID else { return }
        activeRequestID = nil
        isImporting = false
    }

    func cancel() {
        activeRequestID = nil
        isImporting = false
    }

    func reset() {
        cancel()
        url = ""
        result = nil
        failure = nil
        saveErrorMessage = nil
    }

    func save(using store: RecipeStore) async -> Bool {
        guard let result else { return false }
        isSaving = true
        saveErrorMessage = nil
        defer { isSaving = false }

        do {
            _ = try await store.save(
                id: nil,
                expectedVersion: nil,
                values: result.draft
            )
            return true
        } catch {
            saveErrorMessage = error.localizedDescription
            return false
        }
    }
}

struct RecipeImportView: View {
    @State private var importer = RecipeImportViewModel()
    @State private var importTask: Task<Void, Never>?
    @State private var editorDraft: RecipeWrite?
    @State private var showingEditor = false

    let store: RecipeStore
    let onSaved: () -> Void

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Import")
                .toolbar {
                    if importer.result != nil || importer.failure != nil {
                        Button("New URL") { importer.reset() }
                    }
                }
        }
        .sheet(isPresented: $showingEditor) {
            NavigationStack {
                RecipeEditorView(store: store, draft: editorDraft) {
                    importer.reset()
                    onSaved()
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showingEditor = false }
                    }
                }
            }
        }
        .onDisappear {
            importTask?.cancel()
            importer.cancel()
        }
    }

    @ViewBuilder
    private var content: some View {
        if importer.isImporting {
            importingView
        } else if let result = importer.result {
            review(result)
        } else if let failure = importer.failure {
            failureView(failure)
        } else {
            entryView
        }
    }

    private var entryView: some View {
        Form {
            Section {
                HStack {
                    TextField("https://example.com/recipe", text: $importer.url)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .submitLabel(.go)
                        .onSubmit(startImport)
                        .accessibilityIdentifier("import-url")

                    Button("Paste") {
                        importer.url = UIPasteboard.general.string ?? ""
                    }
                    .accessibilityIdentifier("import-paste")
                }

                Button("Import recipe", action: startImport)
                    .buttonStyle(.borderedProminent)
                    .disabled(importer.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("import-start")
            } header: {
                Text("Recipe URL")
            } footer: {
                Text("Paste a public recipe page. Nothing is saved until you confirm it.")
            }
        }
    }

    private var importingView: some View {
        VStack(spacing: 20) {
            ProgressView()
                .controlSize(.large)
            Text("Importing recipe")
                .font(.headline)
            Text(importer.url)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Cancel", role: .cancel, action: cancelImport)
                .buttonStyle(.bordered)
                .accessibilityIdentifier("import-cancel")
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func review(_ result: ImportedRecipe) -> some View {
        List {
            if !result.warningMessages.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Some details were not found", systemImage: "exclamationmark.triangle")
                            .font(.headline)
                        Text(result.warningMessages.joined(separator: ", "))
                            .font(.subheadline)
                    }
                    .foregroundStyle(.orange)
                }
            }

            Section("Recipe") {
                Text(result.title ?? "Untitled recipe")
                    .font(.headline)
                sourceLink(result)
            }

            Section("Ingredients") {
                if result.ingredients.isEmpty {
                    Text("No ingredients found")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(result.ingredients.enumerated()), id: \.offset) { _, ingredient in
                        Text(ingredient)
                    }
                }
            }

            Section("Instructions") {
                if result.instructions.isEmpty {
                    Text("No instructions found")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(result.instructions.enumerated()), id: \.offset) { index, text in
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(index + 1).")
                                .foregroundStyle(.secondary)
                            Text(text)
                        }
                    }
                }
            }

            if let saveErrorMessage = importer.saveErrorMessage {
                Section {
                    Text(saveErrorMessage)
                        .foregroundStyle(.red)
                } header: {
                    Text("Couldn't save draft")
                }
            }

            Section {
                HStack {
                    Button("Edit") { openEditor(with: result.draft) }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("import-edit")

                    Spacer()

                    Button("Save", action: save)
                        .buttonStyle(.borderedProminent)
                        .disabled(importer.isSaving)
                        .accessibilityIdentifier("import-save")
                }
            }
        }
        .overlay {
            if importer.isSaving {
                ProgressView("Saving draft")
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private func sourceLink(_ result: ImportedRecipe) -> some View {
        Group {
            if let url = URL(string: result.sourceURL) {
                Link(result.sourceName ?? result.sourceURL, destination: url)
            } else {
                Text(result.sourceName ?? result.sourceURL)
            }
        }
        .font(.subheadline)
    }

    private func failureView(_ failure: ImportFailure) -> some View {
        ContentUnavailableView {
            Label("Couldn't import recipe", systemImage: "exclamationmark.triangle")
        } description: {
            Text(failure.message)
        } actions: {
            if failure.isRetryable {
                Button("Retry", action: startImport)
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("import-retry")
            }
            Button("Create manually") { openEditor(with: nil) }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("import-manual")
        }
    }

    private func startImport() {
        importTask?.cancel()
        importTask = Task {
            await importer.start(using: store)
            importTask = nil
        }
    }

    private func cancelImport() {
        importTask?.cancel()
        importTask = nil
        importer.cancel()
    }

    private func openEditor(with draft: RecipeWrite?) {
        editorDraft = draft
        showingEditor = true
    }

    private func save() {
        Task {
            if await importer.save(using: store) {
                importer.reset()
                onSaved()
            }
        }
    }
}
