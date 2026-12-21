import GoogleSignIn
import Supabase
import SwiftUI

struct MainTabView: View {
    @State private var selectedItem = UniDockItem.kitchen
    @State private var showsNewSheet = false
    @State private var showsManualEditor = false
    @State private var importRoute: ImportRoute?
    @State private var showsDrafts = false
    @State private var folderName = ""
    @State private var folderError: String?
    @State private var isCreatingFolder = false
    @State private var store: RecipeStore
    @State private var mealFeedRefresh = MealFeedRefresh()
    @State private var dockScroll = DockScrollState()
    @State private var dockOverride = UniDockOverride()
    @State private var cookMode = CookMode()
    @State private var mascotStage = UniMascotStage()
    @State private var profilePhoto: URL?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.eligibleSocialAccountID) private var socialAccountID
    @State private var sharedImport: SharedImportInbox.Entry?
    @State private var activeSharedImport: SharedImportInbox.Entry?
    @State private var savedRecipe: Recipe?
    @State private var openingSavedRecipe = false

    /// Height the dock occupies, so lists can scroll clear of it.
    private let dockInset: CGFloat = 64

    private let services: MainTabServices

    init(store: RecipeStore? = nil, services: MainTabServices = .live) {
        _store = State(initialValue: store ?? RecipeStore())
        self.services = services
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            tabs
                .background(UniColor.canvas.ignoresSafeArea())
                .contentMargins(.bottom, dockInset, for: .scrollContent)
                .environment(dockScroll)
                .environment(dockOverride)
                .environment(cookMode)
                .environment(mealFeedRefresh)
                .environment(\.dockStep, stepDock)

            if !dockOverride.isHidden {
                Group {
                    if let actions = dockOverride.actions {
                        UniActionDock(actions: actions)
                            .transition(dockTransition)
                    } else {
                        navigationDock
                            // Cook mode covers the dock without making it
                            // disappear, so its mascot would keep drawing unseen.
                            .environment(\.uniMascotIsOnScreen, !cookMode.isPresented)
                            .transition(dockTransition)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .ignoresSafeArea(.keyboard, edges: .bottom)
            }
        }
        .fullScreenCover(isPresented: $cookMode.isPresented) {
            if let session = cookMode.session {
                CookModeView(session: session)
                    .environment(cookMode)
            }
        }
        .environment(\.uniMascotStage, mascotStage)
        .tint(UniColor.active)
        .scrollIndicators(.hidden)
        .onChange(of: selectedItem) {
            withAnimation(UniMotion.glide) { dockScroll.reset() }
        }
        .uniPanel(isPresented: $showsNewSheet, title: "New") { dismiss in
            NewActionPanel(
                drafts: store.recipes.filter { $0.status == .draft },
                coverRefreshID: store.coverRefreshID(for:),
                choose: chooseNewAction,
                folderName: $folderName,
                folderError: $folderError,
                isCreatingFolder: isCreatingFolder,
                createFolder: { createFolder(dismiss) }
            )
        }
        .sheet(isPresented: $showsManualEditor) {
            NavigationStack {
                RecipeEditorView(store: store) { showsManualEditor = false }
            }
        }
        // Presenting by item gives the screen its link when it is built.
        // A separate flag and link could present it before the link landed.
        .fullScreenCover(item: $importRoute) { route in
            RecipeImportView(store: store, initialURL: route.url) { importRoute = nil }
        }
        .sheet(isPresented: $showsDrafts) {
            DraftsView(store: store)
        }
        .sheet(item: $sharedImport, onDismiss: sharedImportDismissed) { entry in
            RecipeImportView(
                store: store,
                initialURL: entry.sourceURL,
                onClose: { sharedImport = nil }
            ) {
                sharedImport = nil
            }
        }
        .sheet(item: $savedRecipe, onDismiss: showNextSharedImport) { recipe in
            NavigationStack {
                RecipeDetailView(store: store, recipe: recipe)
            }
        }
        .onChange(of: showsNewSheet) { _, isPresented in
            if isPresented {
                folderName = ""
                folderError = nil
            } else {
                showNextSharedImport()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                showSavedRecipeIfNeeded()
                showNextSharedImport()
            }
        }
        .onOpenURL { url in
            guard url.scheme == "uni", url.host() == "recipe",
                  let id = UUID(uuidString: url.lastPathComponent)
            else { return }
            Task {
                savedRecipe = try? await store.recipe(id: id)
                if savedRecipe != nil { services.clearSavedRecipe() }
            }
        }
        .task {
            showSavedRecipeIfNeeded()
            showNextSharedImport()
            profilePhoto = await services.profilePhoto()
        }
    }

    private func showNextSharedImport() {
        guard !showsNewSheet, sharedImport == nil, activeSharedImport == nil,
              savedRecipe == nil, !openingSavedRecipe,
              let entry = services.nextImport()
        else { return }
        activeSharedImport = entry
        sharedImport = entry
    }

    private func showSavedRecipeIfNeeded() {
        guard !openingSavedRecipe, savedRecipe == nil,
              let saved = services.savedRecipe()
        else { return }
        openingSavedRecipe = true
        Task {
            defer {
                openingSavedRecipe = false
                if savedRecipe == nil { showNextSharedImport() }
            }
            guard let userID = await services.userID() else { return }
            guard userID == saved.userID else {
                services.clearSavedRecipe()
                return
            }
            savedRecipe = try? await store.recipe(id: saved.recipeID)
            if savedRecipe != nil { services.clearSavedRecipe() }
        }
    }

    private func sharedImportDismissed() {
        if let entry = activeSharedImport {
            services.removeImport(entry)
        }
        activeSharedImport = nil
        DispatchQueue.main.async { showNextSharedImport() }
    }

    private var dockTransition: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
    }

    private var navigationDock: some View {
        let resume: (() -> Void)? = cookMode.session == nil ? nil : { cookMode.resume() }
        let title = "Back to cooking \(cookMode.session?.recipeTitle ?? "")"
        // Ticks so a timer running out turns the play glyph into a bell.
        return TimelineView(.periodic(from: .now, by: 1)) { context in
            UniDock(
                selection: $selectedItem,
                compactness: dockScroll.compactness,
                profilePhoto: profilePhoto,
                resumeCooking: resume,
                resumeTitle: title,
                cookTimer: cookMode.session?.dockTimer(at: context.date)
            )
        }
    }

    /// A swipe slides to the neighbouring destination; dock taps switch
    /// straight away.
    private func stepDock(_ step: Int) {
        let items = UniDockItem.allCases
        guard let index = items.firstIndex(of: selectedItem),
              items.indices.contains(index + step)
        else { return }
        withAnimation(UniMotion.glide) { selectedItem = items[index + step] }
    }

    private func chooseNewAction(_ action: NewPanelAction) {
        showsNewSheet = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            switch action {
            case .scratch: showsManualEditor = true
            case .importLink(let url):
                importRoute = ImportRoute(url: url)
            case .drafts: showsDrafts = true
            }
        }
    }

    private func createFolder(_ dismiss: @escaping () -> Void) {
        let name = folderName
        Task {
            isCreatingFolder = true
            defer { isCreatingFolder = false }
            do {
                try await store.createFolder(named: name)
                dismiss()
            } catch {
                folderError = error.localizedDescription
            }
        }
    }

    /// Every destination stays alive so switching away and back keeps its
    /// navigation state.
    private var tabs: some View {
        ZStack {
            destination(.feed) {
                NavigationStack {
                    if socialAccountID != nil {
                        SocialMealFeedView(kitchen: store)
                    } else if !SocialFeedAvailability.isEnabled && InternalPrototypeFeed.isEnabled {
                        InternalPrototypeFeed()
                    } else {
                        ComingSoonView(
                            title: "Feed",
                            systemImage: "square.stack",
                            goal: "Recipes from everyone else."
                        )
                    }
                }
                .id(socialAccountID)
            }

            destination(.kitchen) {
                LibraryView(store: store) {
                    showsNewSheet = true
                }
            }

            destination(.profile) {
                ProfileView(store: store)
            }
        }
        .environment(store)
    }

    /// Destinations wait just off to the side they sit on in the dock, so an
    /// animated switch slides the new one in and the old one out.
    private func slideOffset(for item: UniDockItem) -> CGFloat {
        let items = UniDockItem.allCases
        guard let index = items.firstIndex(of: item),
              let selected = items.firstIndex(of: selectedItem),
              index != selected
        else { return 0 }
        return index < selected ? -UniSpace.s12 : UniSpace.s12
    }

    @ViewBuilder
    private func destination(
        _ item: UniDockItem,
        @ViewBuilder content: () -> some View
    ) -> some View {
        let isActive = selectedItem == item
        content()
            .offset(x: slideOffset(for: item))
            .opacity(isActive ? 1 : 0)
            .allowsHitTesting(isActive)
            .accessibilityHidden(!isActive)
            .environment(\.uniMascotIsOnScreen, isActive)
    }
}

private struct ImportRoute: Identifiable {
    let id = UUID()
    let url: String
}

private enum NewPanelAction {
    case scratch
    case importLink(String)
    case drafts
}

private enum NewPanelRoute: Hashable {
    case recipe
    case folder
}

private struct NewActionPanel: View {
    @State private var path: [NewPanelRoute] = []
    let drafts: [Recipe]
    let coverRefreshID: (UUID) -> UUID
    let choose: (NewPanelAction) -> Void
    @Binding var folderName: String
    @Binding var folderError: String?
    let isCreatingFolder: Bool
    let createFolder: () -> Void

    var body: some View {
        NavigationStack(path: $path) {
            menu
                .navigationDestination(for: NewPanelRoute.self) { route in
                    switch route {
                    case .recipe:
                        NewRecipePage(
                            startFromScratch: { choose(.scratch) },
                            importLink: { choose(.importLink($0)) }
                        )
                        .navigationTitle("Import from")
                        .navigationBarTitleDisplayMode(.inline)
                    case .folder:
                        FolderCreationPanel(
                            name: $folderName,
                            errorMessage: folderError,
                            isCreating: isCreatingFolder,
                            create: createFolder,
                            cancel: { path.removeLast() }
                        )
                        .navigationTitle("New folder")
                        .navigationBarTitleDisplayMode(.inline)
                    }
                }
        }
        // BottomPanel measures its scroll content. Give the navigation stack
        // a finite viewport instead of relying on its intrinsic height.
        .frame(height: path.isEmpty ? 160 : 250)
    }

    private var menu: some View {
        HStack(alignment: .center, spacing: UniSpace.s4) {
            UniPanelActionList(actions: [
                UniPanelAction("New recipe") { path.append(.recipe) },
                UniPanelAction("New folder") {
                    folderName = ""
                    folderError = nil
                    path.append(.folder)
                },
            ])

            DraftPreviewButton(drafts: drafts, coverRefreshID: coverRefreshID) {
                choose(.drafts)
            }
            .padding(.trailing, UniSpace.s5)
        }
        .padding(.top, UniSpace.s5)
        .padding(.bottom, UniSpace.s6)
    }
}

/// Platform services used by the kitchen shell. Tests substitute dependencies,
/// not screens or event handlers.
struct MainTabServices {
    let nextImport: @MainActor () -> SharedImportInbox.Entry?
    let savedRecipe: @MainActor () -> SharedImportInbox.SavedRecipe?
    let clearSavedRecipe: @MainActor () -> Void
    let removeImport: @MainActor (SharedImportInbox.Entry) -> Void
    let userID: @MainActor () async -> UUID?
    let profilePhoto: @MainActor () async -> URL?

    static let live = Self(
        nextImport: { SharedImportInbox.next() },
        savedRecipe: { SharedImportInbox.savedRecipe() },
        clearSavedRecipe: { SharedImportInbox.clearSavedRecipe() },
        removeImport: { SharedImportInbox.remove($0) },
        userID: { try? await supabase.auth.session.user.id },
        profilePhoto: {
            guard let metadata = try? await supabase.auth.session.user.userMetadata else { return nil }
            return ProfilePhoto.url(
                avatarURL: metadata["avatar_url"]?.stringValue,
                picture: metadata["picture"]?.stringValue
            )
        }
    )
}

/// Where a cook's profile photo lives in their sign-in details. Google
/// sign-in supplies one; Apple doesn't.
nonisolated enum ProfilePhoto {
    static func url(avatarURL: String?, picture: String?) -> URL? {
        [avatarURL, picture]
            .compactMap { $0 }
            .first { !$0.isEmpty }
            .flatMap(URL.init(string:))
    }
}

private struct ProfileView: View {
    @AppStorage(RecipeViewMode.storageKey) private var viewMode: RecipeViewMode = .gallery
    @State private var showsDeleteConfirmation = false
    @State private var isDeleting = false
    @State private var errorMessage: String?
    @Environment(\.eligibleSocialAccountID) private var socialAccountID
    let store: RecipeStore

    var body: some View {
        NavigationStack {
            UniScreen("Profile", swipesBetweenTabs: true) {
                ScrollView {
                    VStack(alignment: .leading, spacing: UniSpace.s6) {
                        if socialAccountID != nil {
                            NavigationLink {
                                SocialAccessBoundary { OwnSocialMealsView() }
                            } label: {
                                Label("Meals", systemImage: "photo.on.rectangle")
                                    .uniText(UniFont.body)
                                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                                    .padding(.horizontal, UniSpace.s4)
                                    .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.md))
                            }
                            .buttonStyle(.plain)
                        }

                        VStack(alignment: .leading, spacing: UniSpace.s3) {
                            Text("Recipe layout")
                                .uniText(UniFont.section)
                            HStack(spacing: UniSpace.s2) {
                                ForEach(RecipeViewMode.allCases) { mode in
                                    Button {
                                        viewMode = mode
                                    } label: {
                                        Label(mode.title, systemImage: mode.systemImage)
                                            .font(UniFont.button.font)
                                            .foregroundStyle(viewMode == mode ? UniColor.selectedInk : UniColor.ink1)
                                            .frame(maxWidth: .infinity, minHeight: 52)
                                            .background(
                                                viewMode == mode ? UniColor.tealWash : UniColor.surfaceWarm2,
                                                in: RoundedRectangle(cornerRadius: UniRadius.md)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(viewMode == mode ? .isSelected : [])
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: UniSpace.s3) {
                            Text("Offline recipes")
                                .uniText(UniFont.section)
                            Text("Recipes and covers save automatically for offline reading.")
                                .uniText(UniFont.bodySmall)
                                .foregroundStyle(UniColor.ink3)

                            if !store.folders.isEmpty {
                                VStack(spacing: 0) {
                                    ForEach(store.folders) { folder in
                                        Toggle(folder.name, isOn: Binding(
                                            get: { !store.offlineDisabledFolderIDs.contains(folder.id) },
                                            set: { enabled in
                                                Task { await store.setOfflineCaching(enabled, for: folder) }
                                            }
                                        ))
                                        .tint(UniColor.selected)
                                        .padding(.horizontal, UniSpace.s4)
                                        .frame(minHeight: 52)

                                        if folder.id != store.folders.last?.id {
                                            Rectangle()
                                                .fill(UniColor.hairline)
                                                .frame(height: 1)
                                                .padding(.leading, UniSpace.s4)
                                        }
                                    }
                                }
                                .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.md))
                            }

                            Button {
                                Task { await store.offloadOfflineData() }
                            } label: {
                                Text("Offload saved recipes")
                                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                                    .padding(.horizontal, UniSpace.s4)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(UniColor.ink1)
                            .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.md))

                            if store.offlineDataOffloaded {
                                Text("Saved data removed. Automatic saving resumes next time you open the app.")
                                    .uniText(UniFont.meta)
                                    .foregroundStyle(UniColor.ink3)
                            }
                        }

                        #if DEBUG
                        NavigationLink("Component catalog") { ComponentCatalog() }
                            .buttonStyle(.plain)
                            .uniText(UniFont.body)
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                            .padding(.horizontal, UniSpace.s4)
                            .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.md))
                        #endif

                        VStack(alignment: .leading, spacing: UniSpace.s2) {
                            VStack(spacing: 0) {
                                Button {
                                    Task {
                                        await store.offloadOfflineData()
                                        GIDSignIn.sharedInstance.signOut()
                                        try? await supabase.auth.signOut()
                                    }
                                } label: {
                                    Text("Sign out")
                                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                                        .padding(.horizontal, UniSpace.s4)
                                        .contentShape(Rectangle())
                                }
                                .foregroundStyle(UniColor.ink1)

                                Rectangle()
                                    .fill(UniColor.hairline)
                                    .frame(height: 1)

                                Button(role: .destructive) {
                                    showsDeleteConfirmation = true
                                } label: {
                                    Text("Delete account")
                                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                                        .padding(.horizontal, UniSpace.s4)
                                        .contentShape(Rectangle())
                                }
                                .foregroundStyle(UniColor.destructive)
                                .disabled(isDeleting)
                            }
                            .buttonStyle(.plain)
                            .font(UniFont.body.font)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.md))

                            Text("Deleting your account permanently removes your recipes, covers, and folders.")
                                .uniText(UniFont.meta)
                                .foregroundStyle(UniColor.ink3)
                        }
                    }
                    .padding(.horizontal, UniSpace.s4)
                    .padding(.top, UniSpace.s4)
                    .padding(.bottom, UniSpace.s12)
                }
                .dockScrollTracking()
            }
            .overlay {
                if isDeleting {
                    ProgressView("Deleting account")
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .confirmationDialog(
                "Delete your account?",
                isPresented: $showsDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete Account", role: .destructive) {
                    Task { await deleteAccount() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("All of your recipes, covers, and folders will be permanently deleted. This cannot be undone.")
            }
            .alert("Couldn’t Delete Account", isPresented: showsError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "Your account could not be deleted.")
            }
        }
    }

    private var showsError: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    private func deleteAccount() async {
        isDeleting = true
        defer { isDeleting = false }

        do {
            try await APIClient(baseURL: Secrets.apiBaseURL).deleteAccount()
            await store.eraseOfflineData()
            GIDSignIn.sharedInstance.signOut()
            try? await supabase.auth.signOut()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}