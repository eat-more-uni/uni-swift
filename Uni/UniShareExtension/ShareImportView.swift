import SwiftUI

struct ShareImportView: View {
    let sourceURL: URL
    let client: ShareImportClient
    let close: () -> Void
    let remind: (UUID) async -> Bool

    @State private var recipe: SharedRecipe?
    @State private var cover: Data?
    @State private var folders: [SharedFolder] = []
    @State private var selectedFolderID: UUID?
    @State private var saved: SharedSaveResult?
    @State private var errorMessage: String?
    @State private var isSaving = false
    @State private var isReminding = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                if let saved {
                    savedView(saved)
                } else if let recipe {
                    preview(recipe)
                } else if let errorMessage {
                    failure(errorMessage)
                } else {
                    importingView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(UniColor.canvas)
        .tint(UniColor.active)
        .task { await load() }
    }

    private var header: some View {
        HStack {
            Text(saved == nil ? "Import to Uni" : "Saved")
                .uniText(UniFont.title2)
            Spacer()
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(UniColor.action)
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel(saved == nil ? "Cancel" : "Done")
            .disabled(isSaving || isReminding)
        }
        .padding(.horizontal, UniSpace.s5)
        .frame(height: 52)
    }

    private var importingView: some View {
        VStack(spacing: UniSpace.s5) {
            UniMascot(size: 72, activity: .loading)
                .padding(.vertical, UniSpace.s6)
            Text("Importing recipe")
                .uniText(UniFont.title2)
            Text(sourceURL.host() ?? sourceURL.absoluteString)
                .uniText(UniFont.meta)
                .lineLimit(1)
            ProgressView()
                .progressViewStyle(.linear)
                .tint(UniColor.active)
                .frame(width: 160)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func preview(_ recipe: SharedRecipe) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UniSpace.s5) {
                if let cover, let image = UIImage(data: cover) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .aspectRatio(3.0 / 4.0, contentMode: .fit)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: UniRadius.lg))
                }

                VStack(alignment: .leading, spacing: UniSpace.s1) {
                    Text(recipe.displayTitle)
                        .uniText(UniFont.display2)
                    if let sourceName = recipe.sourceName {
                        Text(sourceName).uniText(UniFont.meta)
                    }
                }

                folderChoice

                if recipe.warnings.contains("demo_import") {
                    Text("Demo recipe. This link was not analyzed.")
                        .uniText(UniFont.bodySmall)
                        .padding(UniSpace.s3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            UniColor.terracottaWash,
                            in: RoundedRectangle(cornerRadius: UniRadius.sm)
                        )
                } else if !recipe.warnings.isEmpty {
                    Text("Check the recipe before publishing. Some details may be missing.")
                        .uniText(UniFont.bodySmall)
                }

                previewSection("Ingredients") {
                    if recipe.ingredients.isEmpty {
                        Text("No ingredients found").uniText(UniFont.bodySmall)
                    }
                    ForEach(Array(recipe.ingredients.enumerated()), id: \.offset) { _, item in
                        Text(item.displayText)
                            .uniText(UniFont.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                previewSection("Instructions") {
                    if recipe.instructions.isEmpty {
                        Text("No instructions found").uniText(UniFont.bodySmall)
                    }
                    ForEach(Array(recipe.instructions.enumerated()), id: \.offset) { index, step in
                        HStack(alignment: .top, spacing: UniSpace.s3) {
                            Text("\(index + 1)")
                                .uniText(UniFont.overline)
                                .frame(width: 20, alignment: .leading)
                            Text(step).uniText(UniFont.body)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(UniSpace.s4)
                        .background(
                            UniColor.surfaceWarm,
                            in: RoundedRectangle(cornerRadius: UniRadius.md)
                        )
                    }
                }

                if let errorMessage {
                    Text(errorMessage)
                        .uniText(UniFont.bodySmall)
                        .foregroundStyle(UniColor.destructive)
                }
            }
            .padding(.horizontal, UniSpace.s5)
            .padding(.bottom, UniSpace.s6)
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: UniSpace.s3) {
                Button("Save draft") { Task { await save(recipe, status: "draft") } }
                    .buttonStyle(.bordered)
                Button("Publish") { Task { await save(recipe, status: "published") } }
                    .buttonStyle(.borderedProminent)
                    .disabled(!recipe.canPublish)
            }
            .font(UniFont.button.font)
            .frame(maxWidth: .infinity)
            .padding(UniSpace.s3)
            .background(UniColor.surfaceWarm)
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
            .uniText(UniFont.label)
            .padding(UniSpace.s4)
            .background(
                UniColor.surfaceWarm,
                in: RoundedRectangle(cornerRadius: UniRadius.sm)
            )
        }
    }

    private func previewSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: UniSpace.s3) {
            Text(title).uniText(UniFont.section)
            content()
        }
    }

    private func savedView(_ saved: SharedSaveResult) -> some View {
        VStack(spacing: UniSpace.s5) {
            UniMascot(size: 88, entrance: .celebrate)
                .padding(.vertical, UniSpace.s6)
            Text("Recipe saved!").uniText(UniFont.display2)
            ForEach(saved.warnings, id: \.self) { warning in
                Text(warning).uniText(UniFont.bodySmall)
                    .multilineTextAlignment(.center)
            }
            Button("Open recipe") {
                isReminding = true
                Task {
                    let scheduled = await remind(saved.recipeID)
                    isReminding = false
                    if scheduled {
                        close()
                    } else {
                        errorMessage = "Open Uni from your Home Screen. Your recipe will appear there."
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(isReminding)
            Text("We’ll send a notification to open Uni.")
                .uniText(UniFont.meta)
                .multilineTextAlignment(.center)
            if let errorMessage {
                Text(errorMessage).uniText(UniFont.bodySmall)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(UniSpace.s6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func failure(_ message: String) -> some View {
        VStack(spacing: UniSpace.s5) {
            UniMascot(size: 72, entrance: .retry)
                .padding(.vertical, UniSpace.s6)
            Text("Couldn’t import recipe").uniText(UniFont.title2)
            Text(message).uniText(UniFont.bodySmall)
                .multilineTextAlignment(.center)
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
        .padding(UniSpace.s6)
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
