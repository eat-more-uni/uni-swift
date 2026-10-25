import Observation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

nonisolated struct ImportedIngredient: Decodable, Equatable {
    let text: String
    let quantity: String?
    let unit: String?

    init(text: String, quantity: String? = nil, unit: String? = nil) {
        self.text = text
        self.quantity = quantity
        self.unit = unit
    }

    init(from decoder: Decoder) throws {
        if let text = try? decoder.singleValueContainer().decode(String.self) {
            self.init(text: text)
            return
        }

        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            text: try values.decode(String.self, forKey: .text),
            quantity: try values.decodeIfPresent(String.self, forKey: .quantity),
            unit: try values.decodeIfPresent(String.self, forKey: .unit)
        )
    }

    private enum CodingKeys: CodingKey {
        case text
        case quantity
        case unit
    }
}

nonisolated struct ImportedRecipe: Decodable, Equatable {
    let sourceURL: String
    let sourceName: String?
    let title: String?
    let ingredients: [ImportedIngredient]
    let instructions: [String]
    let imageURL: String?
    let notes: String?
    let tags: [String]
    let warnings: [String]

    init(
        sourceURL: String,
        sourceName: String?,
        title: String?,
        ingredients: [ImportedIngredient],
        instructions: [String],
        imageURL: String?,
        warnings: [String],
        notes: String? = nil,
        tags: [String] = []
    ) {
        self.sourceURL = sourceURL
        self.sourceName = sourceName
        self.title = title
        self.ingredients = ingredients
        self.instructions = instructions
        self.imageURL = imageURL
        self.notes = notes
        self.tags = tags
        self.warnings = warnings
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        sourceURL = try values.decode(String.self, forKey: .sourceURL)
        sourceName = try values.decodeIfPresent(String.self, forKey: .sourceName)
        title = try values.decodeIfPresent(String.self, forKey: .title)
        ingredients = try values.decodeIfPresent(
            [ImportedIngredient].self,
            forKey: .ingredients
        ) ?? []
        instructions = try values.decodeIfPresent([String].self, forKey: .instructions) ?? []
        imageURL = try values.decodeIfPresent(String.self, forKey: .imageURL)
        notes = try values.decodeIfPresent(String.self, forKey: .notes)
        tags = try values.decodeIfPresent([String].self, forKey: .tags) ?? []
        warnings = try values.decodeIfPresent([String].self, forKey: .warnings) ?? []
    }

    var draft: RecipeWrite {
        RecipeWrite(
            title: title ?? "",
            sourceURL: sourceURL.isEmpty ? nil : sourceURL,
            sourceName: sourceName,
            notes: notes,
            status: .draft,
            tags: tags,
            ingredients: ingredients.map {
                IngredientWrite(id: UUID(), text: $0.text, quantity: $0.quantity, unit: $0.unit)
            },
            instructions: instructions.map { InstructionWrite(id: UUID(), text: $0) }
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
        case notes, tags
        case warnings
    }
}

@MainActor
@Observable
final class RecipeImportViewModel {
    var url = ""
    var text = ""
    var importingText = false
    private(set) var result: ImportedRecipe?
    private(set) var coverData: Data?
    private(set) var coverWarning: String?
    private(set) var failure: ImportFailure?
    private(set) var isImporting = false

    private var activeRequestID: UUID?

    func start(using store: RecipeStore) async {
        let requestURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let requestText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard importingText ? !requestText.isEmpty : !requestURL.isEmpty else { return }

        let requestID = UUID()
        activeRequestID = requestID
        result = nil
        coverData = nil
        coverWarning = nil
        failure = nil
        isImporting = true

        do {
            let imported: ImportedRecipe
            if importingText {
                imported = try await store.importRecipe(
                    text: requestText,
                    sourceURL: requestURL.isEmpty ? nil : requestURL
                )
            } else {
                imported = try await store.importRecipe(from: requestURL)
            }
            guard activeRequestID == requestID, !Task.isCancelled else { return }
            if let imageURL = imported.imageURL {
                do {
                    let cover = try await store.importCover(from: imageURL)
                    let mimeType = cover.contentType.split(separator: ";", maxSplits: 1)
                        .first.map(String.init) ?? ""
                    guard let contentType = UTType(mimeType: mimeType) else {
                        throw CoverError.notImage
                    }
                    coverData = try CoverUpload.prepareImportedCover(
                        data: cover.data,
                        contentTypes: [contentType],
                        sourceURL: imported.sourceURL
                    )
                } catch is CancellationError {
                    return
                } catch {
                    coverWarning = "Cover image"
                }
            }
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
        text = ""
        importingText = false
        result = nil
        coverData = nil
        coverWarning = nil
        failure = nil
    }

    func switchToText() {
        importingText = true
        failure = nil
    }
}

@MainActor
@Observable
final class ImportEditorSession {
    var isPresented = false
    private var completed = false

    func present() {
        completed = false
        isPresented = true
    }

    func saved() {
        completed = true
        isPresented = false
    }

    func finishDismissal() -> Bool {
        defer { completed = false }
        return completed
    }
}

struct RecipeImportView: View {
    @State private var importer = RecipeImportViewModel()
    @State private var importTask: Task<Void, Never>?
    @State private var editorDraft: RecipeWrite?
    @State private var editorWarnings: [String] = []
    @State private var editorCoverData: Data?
    @State private var editorShowsImportSummary = false
    @State private var editorSession = ImportEditorSession()
    @State private var didStartInitialURL = false

    let store: RecipeStore
    let initialURL: String?
    let onClose: (() -> Void)?
    let onSaved: () -> Void

    init(
        store: RecipeStore,
        initialURL: String? = nil,
        onClose: (() -> Void)? = nil,
        onSaved: @escaping () -> Void
    ) {
        self.store = store
        self.initialURL = initialURL
        self.onClose = onClose
        self.onSaved = onSaved
    }

    var body: some View {
        @Bindable var editorSession = editorSession

        NavigationStack {
            content
                .navigationTitle("Import")
                .uniCanvasBackground()
                .toolbar {
                    if let onClose {
                        UniToolbarItem(placement: .cancellationAction) {
                            UniCloseButton("Close") { onClose() }
                        }
                    }
                    if importer.failure != nil {
                        UniToolbarItem(placement: .primaryAction) {
                            UniTextButton("Start over") { importer.reset() }
                        }
                    }
                }
        }
        .sensoryFeedback(.success, trigger: importer.result != nil) { _, imported in imported }
        .sensoryFeedback(.error, trigger: importer.failure != nil) { _, failed in failed }
        .sheet(
            isPresented: $editorSession.isPresented,
            onDismiss: editorDismissed
        ) {
            NavigationStack {
                RecipeEditorView(
                    store: store,
                    draft: editorDraft,
                    pendingCoverData: editorCoverData,
                    showsImportSummary: editorShowsImportSummary,
                    importWarnings: editorWarnings
                ) {
                    editorSession.saved()
                }
                .toolbar {
                    UniToolbarItem(placement: .cancellationAction) {
                        UniCloseButton("Cancel") { editorSession.isPresented = false }
                    }
                }
            }
        }
        .onDisappear {
            importTask?.cancel()
            importer.cancel()
        }
        .task {
            guard !didStartInitialURL, let initialURL else { return }
            didStartInitialURL = true
            importer.url = initialURL
            startImport()
        }
    }

    @ViewBuilder
    private var content: some View {
        if importer.isImporting {
            importingView
        } else if let failure = importer.failure {
            failureView(failure)
        } else {
            entryView
        }
    }

    private var entryView: some View {
        Form {
            Picker("Import from", selection: $importer.importingText) {
                Text("Link").tag(false)
                Text("Text").tag(true)
            }
            .pickerStyle(.segmented)

            if importer.importingText {
                Section {
                    TextEditor(text: $importer.text)
                        .frame(minHeight: 190)
                        .accessibilityIdentifier("import-text")
                    UniTextButton("Paste text") {
                        importer.text = UIPasteboard.general.string ?? ""
                    }
                    Button("Import recipe", action: startImport)
                        .buttonStyle(.borderedProminent)
                        .disabled(importer.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } header: {
                    Text("Recipe text")
                } footer: {
                    Text("Paste the recipe title, ingredients, and instructions. Nothing is saved until you tap Save or Publish.")
                }
            } else {
                Section {
                    HStack {
                        TextField("https://example.com/recipe", text: $importer.url)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                            .submitLabel(.go)
                            .onSubmit(startImport)
                            .accessibilityIdentifier("import-url")

                        UniTextButton("Paste") {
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
                    Text("Paste a public recipe URL. Nothing is saved until you tap Save or Publish.")
                }
            }
        }
    }

    private var importingView: some View {
        VStack(spacing: 20) {
            UniMascot(size: 72, activity: .loading)
                .padding(.vertical, UniSpace.s6)
            Text("Importing recipe")
                .uniText(UniFont.title2)
            Text(importer.importingText ? "Reading recipe text" : importer.url)
                .uniText(UniFont.meta)
                .multilineTextAlignment(.center)
            Button("Cancel", role: .cancel, action: cancelImport)
                .buttonStyle(.bordered)
                .accessibilityIdentifier("import-cancel")
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func failureView(_ failure: ImportFailure) -> some View {
        let manual = UniEmptyState.Action(title: "Create manually") { openEditor(with: nil) }
        let title: String
        switch failure.code {
        case "multiple_recipes": title = "Several recipes found"
        case "no_recipe_found": title = "No recipe found"
        case "post_unavailable": title = "Post unavailable"
        case "social_unavailable": title = "Social import unavailable"
        case "web_unavailable": title = "Website import unavailable"
        case "unsafe_source": title = "Source can't be imported"
        case "screening_unavailable": title = "Recipe import unavailable"
        case "quota_exhausted": title = "Recipe import unavailable"
        case "site_blocked": title = "Site blocked Uni"
        default: title = "Couldn't import recipe"
        }
        return Color.clear.uniEmptyState(
            UniEmptyState(
                title: title,
                message: failure.message,
                systemImage: "exclamationmark.triangle",
                action: failure.code == "site_blocked"
                    ? .init(title: "Import text", perform: importer.switchToText)
                    : (failure.isRetryable ? .init(title: "Retry", perform: startImport) : manual),
                secondaryAction: failure.isRetryable || failure.code == "site_blocked" ? manual : nil,
                mascot: .init(entrance: .retry)
            ),
            when: true
        )
    }

    private func startImport() {
        importTask?.cancel()
        importTask = Task {
            await importer.start(using: store)
            if let result = importer.result {
                openEditor(
                    with: result.draft,
                    coverData: importer.coverData,
                    warnings: result.warningMessages + [importer.coverWarning].compactMap { $0 },
                    showsImportSummary: true
                )
            }
            importTask = nil
        }
    }

    private func cancelImport() {
        importTask?.cancel()
        importTask = nil
        importer.cancel()
    }

    private func openEditor(
        with draft: RecipeWrite?,
        coverData: Data? = nil,
        warnings: [String] = [],
        showsImportSummary: Bool = false
    ) {
        editorDraft = draft
        editorCoverData = coverData
        editorWarnings = warnings
        editorShowsImportSummary = showsImportSummary
        editorSession.present()
    }

    private func editorDismissed() {
        editorCoverData = nil
        importer.reset()
        if editorSession.finishDismissal() {
            onSaved()
        }
    }
}
