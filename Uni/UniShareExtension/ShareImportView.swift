import SwiftUI

struct ShareImportView: View {
    let sourceURL: URL
    let client: ShareImportClient
    let close: () -> Void
    let openRecipe: (UUID, @escaping (Bool) -> Void) -> Void

    @State private var recipe: SharedRecipe?
    @State private var cover: Data?
    @State private var folders: [SharedFolder] = []
    @State private var selectedFolderID: UUID?
    @State private var saved: SharedSaveResult?
    @State private var errorMessage: String?
    @State private var isSaving = false
    @State private var isOpening = false

    var body: some View {
        NavigationStack {
            Group {
                if let saved {
                    savedView(saved)
                } else if let recipe {
                    preview(recipe)
                } else if let errorMessage {
                    failure(errorMessage)
                } else {
                    ProgressView("Importing recipe…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle(saved == nil ? "Import to Uni" : "Saved")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(saved == nil ? "Cancel" : "Done", action: close)
                        .disabled(isSaving || isOpening)
                }
            }
        }
        .task { await load() }
    }

    private func preview(_ recipe: SharedRecipe) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let cover, let image = UIImage(data: cover) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(recipe.displayTitle)
                        .font(.title2.bold())
                    if let sourceName = recipe.sourceName {
                        Text(sourceName).foregroundStyle(.secondary)
                    }
                }

                folderChoice

                if !recipe.warnings.isEmpty {
                    Text("Check the recipe before publishing. Some details may be missing.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                previewSection("Ingredients") {
                    if recipe.ingredients.isEmpty {
                        Text("No ingredients found").foregroundStyle(.secondary)
                    }
                    ForEach(Array(recipe.ingredients.enumerated()), id: \.offset) { _, item in
                        Text(item.displayText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                previewSection("Instructions") {
                    if recipe.instructions.isEmpty {
                        Text("No instructions found").foregroundStyle(.secondary)
                    }
                    ForEach(Array(recipe.instructions.enumerated()), id: \.offset) { index, step in
                        Text("\(index + 1). \(step)")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red).font(.footnote)
                }
            }
            .padding(20)
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 12) {
                Button("Save draft") { Task { await save(recipe, status: "draft") } }
                    .buttonStyle(.bordered)
                Button("Publish") { Task { await save(recipe, status: "published") } }
                    .buttonStyle(.borderedProminent)
                    .disabled(!recipe.canPublish)
            }
            .frame(maxWidth: .infinity)
            .padding(12)
            .background(.regularMaterial)
            .disabled(isSaving)
        }
    }

    private var folderChoice: some View {
        Menu {
            Button("All recipes") { selectedFolderID = nil }
            ForEach(folders) { folder in
                Button(folder.name) { selectedFolderID = folder.id }
            }
        } label: {
            HStack {
                Label("Save to", systemImage: "folder")
                Spacer()
                Text(folders.first { $0.id == selectedFolderID }?.name ?? "All recipes")
                Image(systemName: "chevron.up.chevron.down")
            }
            .padding(14)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func previewSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content()
        }
    }

    private func savedView(_ saved: SharedSaveResult) -> some View {
        VStack(spacing: 18) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 70))
                .foregroundStyle(.green)
                .symbolEffect(.bounce, value: saved.recipeID)
            Text("Recipe saved!").font(.title2.bold())
            ForEach(saved.warnings, id: \.self) { warning in
                Text(warning).font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button("Open recipe") {
                isOpening = true
                Task {
                    try? await Task.sleep(for: .seconds(5))
                    if isOpening {
                        isOpening = false
                        errorMessage = "Open Uni from your Home Screen. Your recipe will appear there."
                    }
                }
                openRecipe(saved.recipeID) { opened in
                    isOpening = false
                    if opened {
                        close()
                    } else {
                        errorMessage = "Open Uni from your Home Screen. Your recipe will appear there."
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(isOpening)
            if let errorMessage {
                Text(errorMessage).font(.footnote)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func failure(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle)
            Text(message).multilineTextAlignment(.center)
            Button("Save link for later") {
                do {
                    try SharedImportInbox.enqueue(sourceURL)
                    close()
                } catch {
                    errorMessage = "Couldn’t save this link. Try again in Uni."
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func load() async {
        do {
            let imported = try await client.importRecipe(from: sourceURL)
            recipe = imported
            async let availableFolders = try? client.folders()
            async let preparedCover = try? client.cover(for: imported)
            folders = await availableFolders ?? []
            cover = await preparedCover
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func save(_ recipe: SharedRecipe, status: String) async {
        guard !isSaving, saved == nil else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            saved = try await client.save(
                recipe,
                status: status,
                folderID: selectedFolderID,
                cover: cover
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
