import SwiftUI

/// Layout the cover zoom needs before a recipe has laid itself out.
enum RecipeDetailMetrics {
    /// Space between the top safe area and the cover.
    /// The safe-area boundary sits a few points below the island itself.
    static let heroTopMargin: CGFloat = -1
    static let chromeInset = UniSpace.s1
    /// A guess at the title under the cover.
    static let estimatedSummaryHeight: CGFloat = 72

    /// Where the cover's top sits: clear of the status bar, measured from the
    /// device rather than the view so it holds while the recipe zooms.
    static var heroTop: CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let safeTop = scenes
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .safeAreaInsets.top ?? 0
        return max(0, safeTop + heroTopMargin)
    }

    /// The title locks immediately beneath the floating controls.
    static var pinnedHeaderTop: CGFloat {
        heroTop + UniFloatingButtonMetrics.size + chromeInset
    }
}

struct RecipeDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.closeRecipe) private var closeRecipe
    @Environment(CoverZoomCoordinator.self) private var coverZoom: CoverZoomCoordinator?
    @State private var recipe: Recipe
    @State private var showsDetails: Bool
    @State private var methodPage = RecipeMethodPage.ingredients
    @State private var isDeleting = false
    @State private var showsDeleteConfirmation = false
    @State private var showsFolders = false
    @State private var showsRecipeDetails = false
    @State private var showsOptions = false
    @State private var isEditing = false
    @State private var pendingCook: CookStart?
    @State private var chipPopovers = ChipPopovers()
    @Environment(CookMode.self) private var cookMode: CookMode?
    @State private var isMethodHeaderPinned = false
    @State private var errorTitle = "Recipe Error"
    @State private var errorMessage: String?

    let store: RecipeStore

    /// Opens with what the store already has, so a recipe seen before shows
    /// in full at once and only refreshes behind the scenes.
    init(store: RecipeStore, recipe: Recipe) {
        self.store = store
        let cached = store.cachedRecipe(id: recipe.id)
        _recipe = State(initialValue: cached ?? recipe)
        _showsDetails = State(initialValue: cached != nil)
    }

    var body: some View {
        ZStack(alignment: .top) {
            ScrollView {
                RecipeDetailContent(
                    recipe: recipe,
                    store: store,
                    showsDetails: showsDetails,
                    methodPage: $methodPage,
                    methodHeaderPinned: $isMethodHeaderPinned,
                    reportsLayout: true,
                    showDetails: { showsRecipeDetails = true },
                    save: { Task { await bookmark() } },
                    isCooking: cookMode?.isCooking(recipe.id) == true,
                    isMoving: isMoving,
                    cook: { startCooking(CookStart(stepIndex: $0)) }
                )
                .environment(\.startCooking) { startCooking($0) }
                .environment(chipPopovers)
            }

            UniColor.canvas
                .frame(height: RecipeDetailMetrics.pinnedHeaderTop)
                .opacity(isMethodHeaderPinned ? 1 : 0)
                .allowsHitTesting(false)
                .animation(UniMotion.reveal, value: isMethodHeaderPinned)

            Group {
                topFade
                floatingControls
            }
            .offset(y: isMethodHeaderPinned ? -RecipeDetailMetrics.chromeInset : 0)
            .opacity(isMoving ? 0 : 1)
            .allowsHitTesting(!isMoving)
            .animation(UniMotion.reveal, value: isMethodHeaderPinned)
            .animation(.smooth(duration: 0.2), value: isMoving)
        }
        .chipPopovers(chipPopovers, opensCookModeAt: { stepID in
            recipe.instructions.firstIndex { $0.id == stepID }.map { $0 + 1 }
        }, isAtTimerLimit: {
            // Cooking another recipe replaces its session, so only this
            // recipe's own timers count.
            cookMode?.isCooking(recipe.id) == true && cookMode?.session?.canStartTimer == false
        }) { choice in
            guard let index = recipe.instructions.firstIndex(where: { $0.id == choice.stepID }) else { return }
            startCooking(CookStart(stepIndex: index, timerSeconds: choice.seconds))
        }
        .coordinateSpace(.named(RecipeDetailContent.space))
        .ignoresSafeArea(edges: .top)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .overlay {
            if isDeleting {
                ProgressView("Deleting recipe")
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .task { await load() }
        .onChange(of: methodPage) { _, page in
            coverZoom?.updateDetailLayout(for: recipe.id) { $0.methodPage = page }
        }
        .onAppear { coverZoom?.setDetailOnTop(true, for: recipe.id) }
        .onDisappear { coverZoom?.setDetailOnTop(false, for: recipe.id) }
        .uniPanel(isPresented: $showsOptions) { dismiss in
            UniPanelActionList(actions: [
                UniPanelAction("Edit recipe") { after(dismiss) { isEditing = true } },
                UniPanelAction("Delete recipe", role: .destructive) {
                    after(dismiss) { showsDeleteConfirmation = true }
                },
            ])
        }
        .uniConfirm(
            isPresented: $showsDeleteConfirmation,
            edge: .top,
            title: "Delete \(recipe.displayTitle)?",
            message: "This also deletes its ingredients and instructions. This cannot be undone.",
            choice: .destructive("Delete") { Task { await deleteRecipe() } }
        )
        .uniConfirm(
            isPresented: Binding(get: { pendingCook != nil }, set: { if !$0 { pendingCook = nil } }),
            edge: .top,
            title: "Stop cooking \(cookMode?.recipeWithTimers(otherThan: recipe.id) ?? "")?",
            message: "Its timers stop when you start this recipe.",
            choice: .destructive("Stop and cook this") {
                guard let start = pendingCook else { return }
                pendingCook = nil
                cookMode?.open(recipe, at: start, coverRefreshID: store.coverRefreshID(for: recipe.id))
            }
        )
        .onChange(of: cookMode?.finishedRecipeID) { _, finished in
            if finished == recipe.id { close() }
        }
        .navigationDestination(isPresented: $isEditing) {
            RecipeEditorView(store: store, recipe: recipe) {
                Task { await load() }
            }
        }
        // A recipe opened from its cover drops the dock as part of the zoom.
        .hidesDock(closeRecipe == nil)
        .uniCanvasBackground()
        .uniPanel(isPresented: $showsRecipeDetails, title: "Details") { _ in
            RecipeDetailsPanel(
                recipe: recipe,
                folders: store.folders.filter { recipe.folderIDs.contains($0.id) }
            )
        }
        .uniPanel(isPresented: $showsFolders, title: "Save to folders") { _ in
            FolderMembershipPanel(store: store, recipeID: recipe.id, folderIDs: $recipe.folderIDs)
        }
        .alert(errorTitle, isPresented: showsError) {
            Button("Reload") { Task { await load() } }
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "The recipe could not be deleted.")
        }
    }

    /// Hides the floating controls while the recipe zooms in or out.
    private var isMoving: Bool {
        coverZoom?.movingRecipeID == recipe.id
    }

    private var topFade: some View {
        LinearGradient(
            colors: [
                UniColor.canvas.opacity(0.72),
                UniColor.canvas.opacity(0.36),
                UniColor.canvas.opacity(0)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: RecipeDetailMetrics.heroTop)
        .allowsHitTesting(false)
    }

    /// Back and options, inset into the cover's top corners so their
    /// corners run concentric with it.
    private var floatingControls: some View {
        HStack(spacing: UniSpace.s2) {
            UniFloatingButton("Back", systemImage: "chevron.left") { close() }

            Spacer()

            UniFloatingButton("Recipe options", action: { showsOptions = true }) {
                UniOptionsGlyph()
            }
            .disabled(isDeleting)
        }
        .padding(.horizontal, GalleryLayoutMetrics.bezel + RecipeDetailMetrics.chromeInset)
        .padding(.top, RecipeDetailMetrics.heroTop + RecipeDetailMetrics.chromeInset)
    }

    /// Opens cook mode, asking first when another recipe's timers would stop.
    private func startCooking(_ start: CookStart) {
        guard let cookMode else { return }
        if cookMode.recipeWithTimers(otherThan: recipe.id) != nil {
            pendingCook = start
        } else {
            cookMode.open(recipe, at: start, coverRefreshID: store.coverRefreshID(for: recipe.id))
        }
    }

    /// Closes a panel, then acts once it has lifted away, so one panel never
    /// opens over another that's still leaving.
    private func after(_ dismiss: @escaping () -> Void, _ action: @escaping () -> Void) {
        dismiss()
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            action()
        }
    }

    /// Files an unfiled recipe in Saved straight away, then shows its folders.
    private func bookmark() async {
        showsFolders = true
        guard let saved = FolderMembership.folderToSaveOnOpen(folderIDs: recipe.folderIDs, folders: store.folders)
        else { return }
        recipe.folderIDs.append(saved)
        do {
            try await store.setFolder(saved, for: recipe.id, assigned: true)
        } catch {
            recipe.folderIDs.removeAll { $0 == saved }
        }
    }

    private var showsError: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    /// Closes back to the gallery the way the recipe came in.
    private func close() {
        if let closeRecipe {
            closeRecipe()
        } else {
            dismiss()
        }
    }

    private func load() async {
        do {
            recipe = try await store.recipe(id: recipe.id)
            showsDetails = true
            errorMessage = nil
        } catch {
            errorTitle = "Couldn’t Load Recipe"
            errorMessage = error.localizedDescription
        }
    }

    private func deleteRecipe() async {
        isDeleting = true
        errorMessage = nil
        defer { isDeleting = false }

        do {
            try await store.delete(recipe)
            coverZoom?.recipeWasDeleted(recipe.id)
            close()
        } catch {
            errorTitle = "Couldn’t Delete Recipe"
            errorMessage = error.localizedDescription
        }
    }
}
