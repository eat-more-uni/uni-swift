import Observation
import PhotosUI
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
    let warnings: [String]

    init(
        sourceURL: String,
        sourceName: String?,
        title: String?,
        ingredients: [ImportedIngredient],
        instructions: [String],
        imageURL: String?,
        warnings: [String],
        notes: String? = nil
    ) {
        self.sourceURL = sourceURL
        self.sourceName = sourceName
        self.title = title
        self.ingredients = ingredients
        self.instructions = instructions
        self.imageURL = imageURL
        self.notes = notes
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
        warnings = try values.decodeIfPresent([String].self, forKey: .warnings) ?? []
    }

    var draft: RecipeWrite {
        RecipeWrite(
            title: title ?? "",
            sourceURL: sourceURL.isEmpty ? nil : sourceURL,
            sourceName: sourceName,
            notes: notes,
            status: .draft,
            origin: .imported,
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
            case "caption_text_omitted": "Some caption lines (compare with the original)"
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
        case notes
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
    private(set) var isPhotoImport = false
    private(set) var isSocialCaption = false

    var socialPostLink: URL? {
        guard isSocialCaption,
              var components = URLComponents(string: url.trimmingCharacters(in: .whitespacesAndNewlines))
        else { return nil }
        components.query = nil
        components.fragment = nil
        return components.url
    }

    private var activeRequestID: UUID?

    func start(
        using store: RecipeStore,
        readPhoto: (@MainActor () async throws -> String)? = nil,
        reelCover: @escaping @Sendable (URL) async -> ReelLocalCover = { await ReelLocalCover.fetch(link: $0) }
    ) async {
        let requestURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let requestText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let usesText = importingText
        let hasInput = readPhoto != nil || (usesText ? !requestText.isEmpty : !requestURL.isEmpty)
        guard !Task.isCancelled, hasInput else { return }

        let requestID = UUID()
        activeRequestID = requestID
        result = nil
        coverData = nil
        coverWarning = nil
        failure = nil
        isPhotoImport = readPhoto != nil
        isImporting = true
        // Every exit releases only its own request, including cancellation.
        defer {
            if activeRequestID == requestID {
                activeRequestID = nil
                isImporting = false
            }
        }

        do {
            let imported: ImportedRecipe
            if let readPhoto {
                let recognized = try await readPhoto().trimmingCharacters(in: .whitespacesAndNewlines)
                guard activeRequestID == requestID, !Task.isCancelled else { return }
                guard !recognized.isEmpty else {
                    throw ImportFailure(
                        code: "no_recipe_found",
                        message: "Choose a clear photo that shows the recipe text."
                    )
                }
                guard recognized.unicodeScalars.count <= 8_000 else {
                    throw ImportFailure(code: "too_large", message: "Crop the photo to one recipe and try again.")
                }
                imported = try await store.importRecipe(text: recognized, sourceURL: nil)
            } else if usesText {
                imported = try await store.importRecipe(
                    text: requestText,
                    sourceURL: requestURL.isEmpty ? nil : requestURL
                )
            } else {
                imported = try await store.importRecipe(from: requestURL)
            }
            guard activeRequestID == requestID, !Task.isCancelled else { return }
            var preparedCover: Data?
            var preparedCoverWarning: String?
            if let imageURL = imported.imageURL {
                do {
                    let cover = try await store.importCover(from: imageURL)
                    guard activeRequestID == requestID, !Task.isCancelled else { return }
                    let mimeType = cover.contentType.split(separator: ";", maxSplits: 1)
                        .first.map(String.init) ?? ""
                    guard let contentType = UTType(mimeType: mimeType) else {
                        throw CoverError.notImage
                    }
                    preparedCover = try CoverUpload.prepareImportedCover(
                        data: cover.data,
                        contentTypes: [contentType],
                        sourceURL: imported.sourceURL
                    )
                } catch is CancellationError {
                    return
                } catch {
                    preparedCoverWarning = "Cover image"
                }
            }
            guard activeRequestID == requestID, !Task.isCancelled else { return }
            if preparedCover == nil, !usesText || isSocialCaption, readPhoto == nil,
               let link = URL(string: requestURL), ReelLocalCover.isReelLink(link) {
                let local = await reelCover(link)
                guard activeRequestID == requestID, !Task.isCancelled else { return }
                let outcome = await ShareCover.resolve(
                    thumbnail: local.thumbnail,
                    frame: local.frame,
                    remote: nil,
                    prepare: { data in
                        try CoverUpload.prepareImportedCover(
                            data: data,
                            contentTypes: [ShareCover.contentType(of: data)],
                            sourceURL: imported.sourceURL
                        )
                    }
                )
                preparedCover = outcome.data
                preparedCoverWarning = outcome.data == nil ? "Cover image" : nil
            }
            guard activeRequestID == requestID, !Task.isCancelled else { return }
            // Superseded cover requests cannot overwrite the next import.
            coverData = preparedCover
            coverWarning = preparedCoverWarning
            result = imported
        } catch is CancellationError {
            return
        } catch {
            guard activeRequestID == requestID, !Task.isCancelled else { return }
            if case RecipeError.importFailed(let importFailure) = error {
                if !usesText, readPhoto == nil, importFailure.code == "social_caption_required" {
                    isSocialCaption = true
                    url = requestURL
                    text = ""
                    switchToText()
                } else {
                    failure = importFailure
                }
            } else if let importFailure = error as? ImportFailure {
                failure = importFailure
            } else {
                failure = ImportFailure(
                    code: "client_error",
                    message: error.localizedDescription
                )
            }
        }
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
        isPhotoImport = false
        isSocialCaption = false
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

struct RecipeImportView: View {
    @State private var importer = RecipeImportViewModel()
    @State private var importTask: Task<Void, Never>?
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var editorDraft: RecipeWrite?
    @State private var editorWarnings: [String] = []
    @State private var editorCoverData: Data?
    @State private var editorShowsImportSummary = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The editor replaces the import on this screen, rising from the
    /// bottom; closing it closes the screen. An imported recipe's editor is
    /// built out of sight while the food bounces, so its first layout can't
    /// stall the reveal.
    @State private var showsEditor = false
    /// Whether the link from the + panel has begun importing.
    @State private var startedInitialURL = false
    /// Whether the editor has been built, which holds back the landing.
    @State private var editorBuilt = false
    /// Whether the editor has risen into place.
    @State private var editorRaised = false
    /// Whether the import is still under the editor.
    @State private var showsStage = true
    /// The imported recipe from when its food starts landing until its
    /// editor pushes in.
    @State private var revealedResult: ImportedRecipe?

    let store: RecipeStore
    /// A link from the + panel or iOS Share, imported as soon as the
    /// screen opens.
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
        NavigationStack {
            content
                .navigationTitle("Import")
                .uniCanvasBackground()
                .toolbar {
                    UniToolbarItem(placement: .cancellationAction) {
                        UniCloseButton(action: closeImport)
                            .accessibilityIdentifier("import-close")
                    }
                    if importTask == nil, !showsEditor, importer.failure != nil || importer.isSocialCaption {
                        UniToolbarItem(placement: .primaryAction) {
                            UniTextButton("Start over") { importer.reset() }
                        }
                    }
                }
        }
        .sensoryFeedback(.success, trigger: importer.result != nil) { _, imported in imported }
        .sensoryFeedback(.error, trigger: importer.failure != nil) { _, failed in failed }
        .onAppear {
            guard startsOnAppear, let initialURL, importer.url.isEmpty else { return }
            startedInitialURL = true
            importer.url = initialURL
            startImport()
        }
        .onChange(of: selectedPhoto) { _, item in
            guard let item else { return }
            selectedPhoto = nil
            guard !importer.isImporting, !showsEditor else { return }
            startImport(readPhoto: { try await PhotoRecipeText.read(from: item) })
        }
        // Close is the only way out while the import runs, and it cancels
        // it. Cancelling on disappear instead broke the + panel: presenting
        // removes and re-adds this screen, which cancelled the import.
        .interactiveDismissDisabled(importer.isImporting)
    }

    /// The editor pops up from the bottom of the panel over the import.
    private var content: some View {
        GeometryReader { geometry in
            let travel = geometry.size.height + geometry.safeAreaInsets.bottom
            ZStack(alignment: .top) {
                if showsStage {
                    stage
                }
                if showsEditor {
                    RecipeEditorView(
                        store: store,
                        draft: editorDraft,
                        pendingCoverData: editorCoverData,
                        showsImportSummary: editorShowsImportSummary,
                        importWarnings: editorWarnings,
                        isRaised: editorRaised,
                        onSaved: onSaved
                    )
                    .offset(y: editorRaised ? 0 : travel)
                    .allowsHitTesting(editorRaised)
                    .accessibilityHidden(!editorRaised)
                    .onAppear { editorBuilt = true }
                }
            }
        }
    }

    @ViewBuilder
    private var stage: some View {
        if importTask != nil || revealedResult != nil || startsOnAppear {
            importingView
        } else if let failure = importer.failure {
            failureView(failure)
        } else {
            entryView
        }
    }

    /// Holds the bouncing food up from the first frame for a link from the +
    /// panel, before its import task starts.
    private var startsOnAppear: Bool {
        initialURL?.isEmpty == false && !startedInitialURL
    }

    private var entryView: some View {
        Form {
            if !importer.isSocialCaption {
                Picker("Import from", selection: $importer.importingText) {
                    Text("Link").tag(false)
                    Text("Text").tag(true)
                }
                .pickerStyle(.segmented)
            }

            if importer.importingText {
                if let post = importer.socialPostLink {
                    Section {
                        Link("Open original post", destination: post)
                    } footer: {
                        Text("If the post has a written recipe, copy it here to make a draft.")
                    }
                }
                Section {
                    TextEditor(text: $importer.text)
                        .frame(minHeight: 190)
                        .accessibilityLabel(importer.isSocialCaption ? "Recipe caption" : "Recipe text")
                        .accessibilityIdentifier("import-text")
                    UniTextButton("Paste text") {
                        importer.text = UIPasteboard.general.string ?? ""
                    }
                    Button("Import recipe", action: startImport)
                        .buttonStyle(.borderedProminent)
                        .disabled(importer.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } header: {
                    Text(importer.isSocialCaption ? "Recipe caption" : "Recipe text")
                } footer: {
                    if importer.isSocialCaption {
                        Text("Use Ingredients and Instructions headings, with one item or step per line. Compare the draft with the caption before saving.")
                    } else {
                        Text("Paste the recipe title, ingredients, and instructions. Nothing is saved until you tap Save or Publish.")
                    }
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
                    Text("Paste a public recipe URL. Uni checks Instagram and TikTok captions for recipe details, not photos or video. Nothing is saved until you tap Save or Publish.")
                }
            }

            if !importer.isSocialCaption {
                Section {
                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        Label("Choose a recipe photo", systemImage: "photo")
                    }
                    .accessibilityIdentifier("import-photo")
                } footer: {
                    Text("Use a screenshot or photo with the recipe written on it.")
                }
            }
        }
    }

    /// The bouncing food fills the screen down to its edge, so the last of
    /// it can drop out of sight. The close button sits where the editor's
    /// will.
    private var importingView: some View {
        ImportCard(
            url: importer.isPhotoImport ? "" : importer.url,
            status: importer.isPhotoImport ? "Reading the recipe photo" :
                (importer.importingText ? "Reading the recipe text" : "Reading the recipe"),
            recipeTitle: editorBuilt ? revealedResult.map { $0.title ?? "Untitled recipe" } : nil,
            finished: raiseEditor
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(edges: .bottom)
        .overlay(alignment: .topLeading) {
            UniFloatingButton("Close", systemImage: "xmark", action: closeImport)
                .padding(.horizontal, GalleryLayoutMetrics.bezel + RecipeDetailMetrics.chromeInset)
                .padding(.top, RecipeDetailMetrics.heroTop + RecipeDetailMetrics.chromeInset)
                .ignoresSafeArea(edges: .top)
                .accessibilityIdentifier("import-close")
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private func failureView(_ failure: ImportFailure) -> some View {
        let manual = UniEmptyState.Action(title: "Create manually") { openEditor(with: nil) }
        let title: String
        switch failure.code {
        case "multiple_recipes": title = "Several recipes found"
        case "no_recipe_found": title = "No recipe found"
        case "post_unavailable": title = "Post unavailable"
        case "social_unavailable": title = "Social import unavailable"
        case "unsupported_social_link": title = "Use a direct post link"
        case "social_caption_format": title = "Check the recipe caption"
        case "web_unavailable": title = "Website import unavailable"
        case "unsafe_source": title = "Source can't be imported"
        case "screening_unavailable": title = "Recipe import unavailable"
        case "quota_exhausted": title = "Recipe import unavailable"
        case "site_blocked": title = "Site blocked Uni"
        default: title = "Couldn't import recipe"
        }
        let recovery: UniEmptyState.Action
        if importer.isPhotoImport {
            recovery = .init(title: "Back to import", perform: importer.reset)
        } else if failure.code == "site_blocked" {
            recovery = .init(title: "Import text", perform: importer.switchToText)
        } else if failure.code == "unsupported_social_link" {
            recovery = .init(title: "Back to links", perform: importer.reset)
        } else if failure.isRetryable {
            recovery = .init(title: "Retry", perform: startImport)
        } else if importer.isSocialCaption {
            recovery = .init(title: "Edit caption", perform: importer.switchToText)
        } else {
            recovery = manual
        }
        return Color.clear.uniEmptyState(
            UniEmptyState(
                title: title,
                message: failure.message,
                systemImage: "exclamationmark.triangle",
                action: recovery,
                secondaryAction: importer.isPhotoImport || importer.isSocialCaption || failure.isRetryable
                    || failure.code == "site_blocked" || failure.code == "unsupported_social_link"
                    ? manual : nil,
                mascot: .init(entrance: .retry)
            ),
            when: true
        )
    }

    private func startImport() { startImport(readPhoto: nil) }

    private func startImport(readPhoto: (@MainActor () async throws -> String)?) {
        importTask?.cancel()
        importTask = Task {
            await importer.start(using: store, readPhoto: readPhoto)
            guard !Task.isCancelled else { return }
            if let result = importer.result {
                revealedResult = result
                buildEditor(
                    with: result.draft,
                    coverData: importer.coverData,
                    warnings: result.warningMessages + [importer.coverWarning].compactMap { $0 },
                    showsImportSummary: true
                )
            }
            importTask = nil
        }
    }

    private func closeImport() {
        importTask?.cancel()
        importTask = nil
        importer.cancel()
        if let onClose { onClose() } else { dismiss() }
    }

    private func openEditor(with draft: RecipeWrite?) {
        buildEditor(with: draft)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(20))
            raiseEditor()
        }
    }

    private func buildEditor(
        with draft: RecipeWrite?,
        coverData: Data? = nil,
        warnings: [String] = [],
        showsImportSummary: Bool = false
    ) {
        editorDraft = draft
        editorCoverData = coverData
        editorWarnings = warnings
        editorShowsImportSummary = showsImportSummary
        showsEditor = true
    }

    private func raiseEditor() {
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.6, bounce: 0.12)) {
            editorRaised = true
        } completion: {
            showsStage = false
        }
    }
}