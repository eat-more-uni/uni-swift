import GoogleSignIn
import Supabase
import SwiftUI

struct MainTabView: View {
    @State private var selectedItem = UniDockItem.kitchen
    @State private var showsNewSheet = false
    @State private var store = RecipeStore()
    @State private var dockScroll = DockScrollState()
    @State private var dockOverride = UniDockOverride()
    @State private var cookMode = CookMode()
    @State private var mascotStage = UniMascotStage()
    @State private var profilePhoto: URL?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Height the dock occupies, so lists can scroll clear of it.
    private let dockInset: CGFloat = 54

    var body: some View {
        ZStack(alignment: .bottom) {
            tabs
                .background(UniColor.canvas.ignoresSafeArea())
                .contentMargins(.bottom, dockInset, for: .scrollContent)
                .environment(dockScroll)
                .environment(dockOverride)
                .environment(cookMode)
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
        .sheet(isPresented: $showsNewSheet) {
            NewSheet(store: store)
        }
        .task {
            guard let metadata = try? await supabase.auth.session.user.userMetadata else { return }
            profilePhoto = ProfilePhoto.url(
                avatarURL: metadata["avatar_url"]?.stringValue,
                picture: metadata["picture"]?.stringValue
            )
        }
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

    /// Every destination stays alive so switching away and back keeps its
    /// navigation state.
    private var tabs: some View {
        ZStack {
            destination(.feed) {
                NavigationStack {
                    ComingSoonView(
                        title: "Feed",
                        systemImage: "square.stack",
                        goal: "Recipes from everyone else."
                    )
                }
            }

            destination(.kitchen) {
                LibraryView(store: store) { showsNewSheet = true }
            }

            destination(.profile) {
                ProfileView()
            }
        }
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

private struct NewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showsImport = false
    @State private var showsDrafts = false
    @State private var showsFolderPrompt = false
    @State private var folderName = ""
    @State private var folderError: String?

    let store: RecipeStore

    var body: some View {
        NavigationStack {
            List {
                NavigationLink {
                    RecipeEditorView(store: store) { dismiss() }
                } label: {
                    Label("Recipe from scratch", systemImage: "square.and.pencil")
                }

                Button {
                    showsImport = true
                } label: {
                    Label("Import from a link", systemImage: "link")
                }

                Button {
                    folderName = ""
                    showsFolderPrompt = true
                } label: {
                    Label("New folder", systemImage: "folder.badge.plus")
                }
            }
            .overlay(alignment: .bottomTrailing) {
                DraftPreviewButton(
                    drafts: drafts,
                    coverRefreshID: store.coverRefreshID(for:)
                ) {
                    showsDrafts = true
                }
                .padding(UniSpace.s5)
            }
            .navigationTitle("New")
            .uniCanvasBackground()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                UniToolbarItem(placement: .cancellationAction) {
                    UniCloseButton("Cancel") { dismiss() }
                }
            }
            .sheet(isPresented: $showsImport) {
                RecipeImportView(store: store) {
                    showsImport = false
                    dismiss()
                }
            }
            .sheet(isPresented: $showsDrafts) {
                DraftsView(store: store)
            }
            .alert("New folder", isPresented: $showsFolderPrompt) {
                TextField("Name", text: $folderName)
                Button("Cancel", role: .cancel) {}
                Button("Create") { createFolder() }
            } message: {
                Text("Name this folder.")
            }
            .alert("Folder error", isPresented: showsFolderError) {
                Button("OK") { folderError = nil }
            } message: {
                Text(folderError ?? "")
            }
        }
    }

    private var drafts: [Recipe] {
        store.recipes.filter { $0.status == .draft }
    }

    private var showsFolderError: Binding<Bool> {
        Binding(
            get: { folderError != nil },
            set: { if !$0 { folderError = nil } }
        )
    }

    private func createFolder() {
        let name = folderName
        Task {
            do {
                try await store.createFolder(named: name)
                dismiss()
            } catch {
                folderError = error.localizedDescription
            }
        }
    }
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

    var body: some View {
        NavigationStack {
            UniScreen("Profile", swipesBetweenTabs: true) {
            List {
                Section("Recipes") {
                    Picker("Layout", selection: $viewMode) {
                        ForEach(RecipeViewMode.allCases) { mode in
                            Label(mode.title, systemImage: mode.systemImage).tag(mode)
                        }
                    }
                }

                #if DEBUG
                Section("Developer") {
                    NavigationLink("Component catalog") { ComponentCatalog() }
                }
                #endif

                Button("Sign out", role: .destructive) {
                    Task {
                        GIDSignIn.sharedInstance.signOut()
                        try? await supabase.auth.signOut()
                    }
                }

                Section {
                    Button("Delete Account", role: .destructive) {
                        showsDeleteConfirmation = true
                    }
                    .disabled(isDeleting)
                } footer: {
                    Text("Permanently deletes your recipes, covers, and folders.")
                }
            }
            .dockScrollTracking()
            .uniCanvasBackground()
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
            GIDSignIn.sharedInstance.signOut()
            try? await supabase.auth.signOut()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
