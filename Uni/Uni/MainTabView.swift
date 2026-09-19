import GoogleSignIn
import Supabase
import SwiftUI

struct MainTabView: View {
    @State private var selectedTab = AppTab.library
    @State private var store = RecipeStore()
    @State private var newEditorID = UUID()

    var body: some View {
        TabView(selection: $selectedTab) {
            LibraryView(store: store) {
                selectedTab = .newRecipe
            }
            .tabItem {
                Label("Library", systemImage: "books.vertical")
            }
            .tag(AppTab.library)

            NavigationStack {
                RecipeEditorView(store: store) {
                    newEditorID = UUID()
                    selectedTab = .library
                }
                .id(newEditorID)
            }
            .tabItem {
                Label("New", systemImage: "plus")
            }
            .tag(AppTab.newRecipe)

            PlaceholderView(
                title: "Import",
                systemImage: "square.and.arrow.down",
                description: "Recipe imports are coming later.",
                actionTitle: "Create Manually"
            ) {
                selectedTab = .newRecipe
            }
            .tabItem {
                Label("Import", systemImage: "square.and.arrow.down")
            }
            .tag(AppTab.importRecipe)

            FolderListView(store: store)
            .tabItem {
                Label("Folders", systemImage: "folder")
            }
            .tag(AppTab.folders)

            ProfileView()
                .tabItem {
                    Label("Profile", systemImage: "person.crop.circle")
                }
                .tag(AppTab.profile)
        }
    }
}

private enum AppTab {
    case library
    case newRecipe
    case importRecipe
    case folders
    case profile
}

private struct PlaceholderView: View {
    let title: String
    let systemImage: String
    let description: String
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label(title, systemImage: systemImage)
            } description: {
                Text(description)
            } actions: {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
            }
            .navigationTitle(title)
        }
    }
}

private struct ProfileView: View {
    @State private var showsDeleteConfirmation = false
    @State private var isDeleting = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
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
            .navigationTitle("Profile")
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
