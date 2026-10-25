import SwiftUI

struct ShareImportView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let sourceURL: URL?
    let sharedText: String?
    let sharedImageURL: String?
    let sharedTags: [String]
    let client: ShareImportClient
    let close: () -> Void
    let remind: (UUID) async -> Bool
    let heightChanged: (CGFloat) -> Void

    @State private var recipe: SharedRecipe?
    @State private var cover: Data?
    @State private var folders: [SharedFolder] = []
    @State private var selectedFolderID: UUID?
    @State private var saved: SharedSaveResult?
    @State private var errorMessage: String?
    @State private var notificationMessage: String?
    @State private var isSaving = false
    @State private var methodPage: MethodPage = .ingredients
    @State private var contentHeight: CGFloat = 0
    @State private var savePanelHeight: CGFloat = 0
    @State private var showsFolderPicker = false
    @State private var showsNewFolderAlert = false
    @State private var newFolderName = ""
    @State private var isCreatingFolder = false
    @State private var folderError: String?
    @State private var showsSavedBanner = false

    private enum MethodPage: Int, CaseIterable {
        case ingredients
        case instructions

        var title: String {
            switch self {
            case .ingredients: "Ingredients"
            case .instructions: "Instructions"
            }
        }
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                header
                Group {
                    if let recipe {
                        preview(recipe)
                    } else if let errorMessage {
                        failure(errorMessage)
                    } else {
                        importingView
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if showsFolderPicker {
                UniColor.ink1.opacity(0.2)
                    .ignoresSafeArea()
                    .onTapGesture { showsFolderPicker = false }
                folderPicker
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }

            if showsSavedBanner {
                savedBanner
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 68 + UniSpace.s2)
            }
        }
        .background(UniColor.canvas)
        .tint(UniColor.active)
        .task { await load() }
        .onChange(of: showsFolderPicker) { _, _ in updateHeight() }
        .alert("New folder", isPresented: $showsNewFolderAlert) {
            TextField("Folder name", text: $newFolderName)
            Button("Cancel", role: .cancel) {}
            Button("Create") { Task { await createFolder() } }
                .disabled(newFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private var header: some View {
        HStack {
            let logoScale = 26.0 / (459.0 - 154.0)
            Image("UniLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 1024 * logoScale, height: 608 * logoScale)
                .padding(EdgeInsets(
                    top: -154 * logoScale,
                    leading: -212 * logoScale,
                    bottom: -(608 - 459) * logoScale,
                    trailing: -(1024 - 812) * logoScale
                ))
                .accessibilityLabel("Uni")
            Spacer()
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(UniColor.action)
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel(saved == nil ? "Cancel" : "Done")
            .disabled(isSaving)
        }
        .padding(.horizontal, UniSpace.s6)
        .frame(height: 68)
    }

    private var importingView: some View {
        VStack(spacing: UniSpace.s5) {
            UniMascot(size: 72, activity: .loading)
                .padding(.vertical, UniSpace.s6)
            Text("Importing recipe")
                .uniText(UniFont.title2)
            Text(sourceURL?.host() ?? "Shared recipe text")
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
            VStack(alignment: .leading, spacing: 0) {
                if let cover, let image = UIImage(data: cover) {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: UniRadius.lg))
                        .padding(.horizontal, UniSpace.s2)
                        .padding(.bottom, UniSpace.s6)
                }

                VStack(alignment: .leading, spacing: UniSpace.s6) {
                    VStack(alignment: .leading, spacing: UniSpace.s1) {
                        Text(recipe.displayTitle)
                            .uniText(UniFont.section)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if let sourceName = recipe.sourceName {
                            Text(sourceName)
                                .uniText(UniFont.label)
                                .foregroundStyle(UniColor.ink3)
                        }
                    }

                    if !recipe.warnings.isEmpty && !recipe.warnings.contains("demo_import") {
                        Text("Check the recipe before saving. Some details may be missing.")
                            .uniText(UniFont.bodySmall)
                    }

                    method(recipe)

                    if let notes = recipe.notes, !notes.isEmpty {
                        VStack(alignment: .leading, spacing: UniSpace.s3) {
                            Text("Notes").uniText(UniFont.title2)
                            Text(notes).uniText(UniFont.bodySmall)
                        }
                    }
                    if let tags = recipe.tags, !tags.isEmpty {
                        Text(tags.joined(separator: " · "))
                            .uniText(UniFont.meta)
                            .foregroundStyle(UniColor.ink3)
                    }
                }
                .padding(.horizontal, UniSpace.s4)
            }
            .padding(.top, UniSpace.s2)
            .padding(.bottom, max(96, savePanelHeight + UniSpace.s6))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                contentHeight = height
                updateHeight()
            }
        }
        .overlay(alignment: .bottom) {
            savePanel(recipe)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                    savePanelHeight = $0
                }
                .padding(.horizontal, UniSpace.s4)
                .padding(.bottom, UniSpace.s3)
        }
    }

    private func method(_ recipe: SharedRecipe) -> some View {
        VStack(alignment: .leading, spacing: UniSpace.s4) {
            UniUnderlinedPicker(
                options: MethodPage.allCases,
                selection: $methodPage,
                title: \.title
            )

            Group {
                switch methodPage {
                case .ingredients: ingredients(recipe)
                case .instructions: instructions(recipe)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 24).onEnded { value in
                    let dx = value.translation.width
                    guard abs(dx) > 50, abs(dx) > abs(value.translation.height) * 1.5 else { return }
                    withAnimation(UniMotion.glide) {
                        methodPage = dx < 0 ? .instructions : .ingredients
                    }
                }
            )
        }
    }

    private func ingredients(_ recipe: SharedRecipe) -> some View {
        VStack(alignment: .leading, spacing: UniSpace.s4) {
            if recipe.ingredients.isEmpty {
                Text("No ingredients found").uniText(UniFont.bodySmall)
            } else {
                VStack(spacing: UniSpace.s4) {
                    ForEach(Array(recipe.ingredients.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .firstTextBaseline, spacing: UniSpace.s3) {
                            Text(item.text)
                                .uniText(UniFont.body)
                                .containerRelativeFrame(.horizontal, alignment: .leading) { length, _ in
                                    max(0, length * 0.70 - UniSpace.s3)
                                }
                            Text([item.quantity, item.unit].compactMap { $0 }.joined(separator: " "))
                                .font(UniFont.body.font.weight(.semibold))
                                .foregroundStyle(UniColor.ink3)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                        .padding(.vertical, UniSpace.s1)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, UniSpace.s2)
            }
            countFooter(recipe.ingredients.count, singular: "ingredient")
        }
    }

    private func instructions(_ recipe: SharedRecipe) -> some View {
        VStack(alignment: .leading, spacing: UniSpace.s4) {
            if recipe.instructions.isEmpty {
                Text("No instructions found").uniText(UniFont.bodySmall)
            } else {
                VStack(spacing: UniSpace.s6) {
                    ForEach(Array(recipe.instructions.enumerated()), id: \.offset) { index, step in
                        VStack(alignment: .leading, spacing: UniSpace.s3) {
                            Text("Step \(index + 1)").uniText(UniFont.overline)
                            Text(step)
                                .uniText(UniFont.body)
                                .lineSpacing(4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(UniSpace.s4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            UniColor.surfaceWarm,
                            in: RoundedRectangle(cornerRadius: UniRadius.md)
                        )
                    }
                }
            }
            countFooter(recipe.instructions.count, singular: "instruction")
        }
    }

    private func countFooter(_ count: Int, singular: String) -> some View {
        Text("\(count) \(count == 1 ? singular : singular + "s")")
            .uniText(UniFont.meta)
            .foregroundStyle(UniColor.gray)
    }

    private var folderPicker: some View {
        VStack(alignment: .leading, spacing: UniSpace.s4) {
            HStack {
                Text("Save to folder").uniText(UniFont.title2)
                Spacer()
                Button { showsFolderPicker = false } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .medium))
                        .frame(width: 32, height: 32)
                }
                .accessibilityLabel("Close folders")
            }

            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    folderOption("All recipes", selected: selectedFolderID == nil) {
                        selectedFolderID = nil
                        showsFolderPicker = false
                    }
                    ForEach(folders) { folder in
                        folderOption(folder.name, selected: selectedFolderID == folder.id) {
                            selectedFolderID = folder.id
                            showsFolderPicker = false
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .frame(height: min(CGFloat(folders.count + 1) * 48, 240))

            Button {
                newFolderName = ""
                folderError = nil
                showsNewFolderAlert = true
            } label: {
                RoundedRectangle(cornerRadius: UniRadius.md)
                    .fill(UniColor.surfaceWarm)
                    .frame(height: 56)
                    .overlay {
                        Image(systemName: "plus")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(UniColor.active)
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: UniRadius.md)
                            .strokeBorder(UniColor.hairline, lineWidth: 1)
                    }
            }
            .buttonStyle(.plain)
            .disabled(isCreatingFolder)
            .accessibilityLabel("New folder")

            if let folderError {
                Text(folderError)
                    .uniText(UniFont.meta)
                    .foregroundStyle(UniColor.destructive)
            }
        }
        .padding(UniSpace.s4)
        .background(UniColor.canvas, in: RoundedRectangle(cornerRadius: UniRadius.lg))
        .uniShadow(.floatMedium)
        .fixedSize(horizontal: false, vertical: true)
        .padding(UniSpace.s3)
    }

    private func folderOption(
        _ title: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .uniText(UniFont.body)
                    .lineLimit(1)
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(UniColor.selected)
                }
            }
            .padding(.horizontal, UniSpace.s2)
            .frame(height: 48)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isCreatingFolder)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var savedBanner: some View {
        Label("Saved to Uni!", systemImage: "checkmark.circle.fill")
            .font(UniFont.button.font)
            .foregroundStyle(UniColor.selectedInk)
            .padding(.horizontal, UniSpace.s4)
            .padding(.vertical, UniSpace.s3)
            .background(UniColor.surfaceWarm, in: Capsule())
            .uniShadow(.floatMedium)
            .transition(.move(edge: .top).combined(with: .opacity))
            .accessibilityAddTraits(.updatesFrequently)
    }

    private func updateHeight() {
        let minimum: CGFloat = showsFolderPicker ? 440 : 300
        heightChanged(min(640, max(minimum, 68 + contentHeight)))
    }

    private func createFolder() async {
        guard !isCreatingFolder else { return }
        isCreatingFolder = true
        folderError = nil
        defer { isCreatingFolder = false }
        do {
            let folder = try await client.createFolder(named: newFolderName)
            folders.append(folder)
            folders.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            selectedFolderID = folder.id
            showsFolderPicker = false
        } catch {
            folderError = error.localizedDescription
        }
    }

    private func savePanel(_ recipe: SharedRecipe) -> some View {
        VStack(alignment: .leading, spacing: UniSpace.s2) {
            HStack(spacing: UniSpace.s3) {
                Button { showsFolderPicker = true } label: {
                    HStack(spacing: UniSpace.s2) {
                        Image(systemName: "folder")
                        Text(folders.first { $0.id == selectedFolderID }?.name ?? "All recipes")
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .uniText(UniFont.label)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(saved != nil || isSaving)
                .accessibilityLabel("Save to folder")

                Button { Task { await save(recipe) } } label: {
                    ZStack {
                        if saved != nil {
                            Image(systemName: "checkmark")
                                .font(.system(size: 21, weight: .bold))
                                .transition(.scale(scale: 0.5).combined(with: .opacity))
                        } else if isSaving {
                            ProgressView()
                                .tint(.white)
                                .transition(.scale(scale: 0.7).combined(with: .opacity))
                        } else {
                            Text("Save")
                                .transition(.scale(scale: 0.7).combined(with: .opacity))
                        }
                    }
                    .foregroundStyle(.white)
                    .font(UniFont.button.font)
                    .frame(width: 104, height: 48)
                    .background(UniColor.active, in: Capsule())
                }
                .buttonStyle(ShareSaveButtonStyle())
                .disabled(!recipe.canPublish || isSaving)
                .allowsHitTesting(saved == nil)
                .accessibilityLabel(saved == nil ? "Save recipe" : "Recipe saved")
                .sensoryFeedback(.impact(weight: .medium), trigger: isSaving)
                .sensoryFeedback(.success, trigger: saved != nil)
            }
            ForEach(saved?.warnings ?? [], id: \.self) { warning in
                Text(warning)
                    .uniText(UniFont.meta)
                    .foregroundStyle(UniColor.destructive)
            }
            if let errorMessage {
                Text(errorMessage)
                    .uniText(UniFont.meta)
                    .foregroundStyle(UniColor.destructive)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let notificationMessage {
                Text(notificationMessage)
                    .uniText(UniFont.meta)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, UniSpace.s4)
        .padding(.vertical, UniSpace.s2)
        .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.lg))
        .uniShadow(.floatMedium)
    }

    private func failure(_ message: String) -> some View {
        VStack(spacing: UniSpace.s5) {
            UniMascot(size: 72, entrance: .retry)
                .padding(.vertical, UniSpace.s6)
            Text("Couldn’t import recipe").uniText(UniFont.title2)
            Text(message).uniText(UniFont.bodySmall)
                .multilineTextAlignment(.center)
            if let sourceURL {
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
        }
        .padding(UniSpace.s6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func load() async {
        do {
            let imported = try await client.importRecipe(
                from: sourceURL, text: sharedText, imageURL: sharedImageURL,
                tags: sharedTags
            )
            if imported.warnings.contains("demo_import") {
                try? await Task.sleep(for: .milliseconds(900))
            }
            recipe = imported
            async let availableFolders = try? client.folders()
            async let preparedCover = try? client.cover(for: imported)
            folders = await availableFolders ?? []
            cover = await preparedCover
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func save(_ recipe: SharedRecipe) async {
        guard !isSaving, saved == nil else { return }
        withAnimation(reduceMotion ? nil : UniMotion.standard) { isSaving = true }
        errorMessage = nil
        defer { isSaving = false }
        do {
            let result = try await client.save(
                recipe,
                status: "published",
                folderID: selectedFolderID,
                cover: cover
            )
            withAnimation(reduceMotion ? nil : UniMotion.pop) {
                saved = result
                isSaving = false
                showsSavedBanner = true
            }
            let scheduled = await remind(result.recipeID)
            if scheduled {
                try? await Task.sleep(for: .milliseconds(2500))
                if result.warnings.isEmpty { close() }
            } else {
                notificationMessage = "Saved. Open Uni to see your recipe."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct ShareSaveButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(UniMotion.standard, value: configuration.isPressed)
    }
}
