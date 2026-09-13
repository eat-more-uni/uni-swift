import GoogleSignIn
import Supabase
import SwiftUI

struct LibraryView: View {
    @State private var store = RecipeStore()
    @State private var stub: LibraryStub?

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Library")
                .toolbar { toolbar }
                .sheet(item: $stub) { stub in
                    NavigationStack {
                        ContentUnavailableView(
                            stub.title,
                            systemImage: stub.systemImage,
                            description: Text(stub.description)
                        )
                        .toolbar {
                            Button("Done") { self.stub = nil }
                        }
                    }
                }
        }
        .task { await store.load() }
    }

    @ViewBuilder
    private var content: some View {
        switch store.loadState {
        case .idle, .loading:
            ProgressView("Loading recipes")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded where store.recipes.isEmpty:
            ContentUnavailableView {
                Label("No recipes yet", systemImage: "book.closed")
            } description: {
                Text("Create a recipe to start your library.")
            } actions: {
                Button("New recipe") { stub = .newRecipe }
                    .buttonStyle(.borderedProminent)
            }
        case .loaded:
            List(store.recipes) { recipe in
                RecipeRow(recipe: recipe)
            }
            .refreshable { await store.load() }
        case .offline:
            unavailable(
                title: "You're offline",
                systemImage: "wifi.slash",
                description: "Check your connection and try again."
            )
        case .failed(let error):
            unavailable(
                title: "Couldn't load recipes",
                systemImage: "exclamationmark.triangle",
                description: error.localizedDescription
            )
        }
    }

    private func unavailable(
        title: String,
        systemImage: String,
        description: String
    ) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(description)
        } actions: {
            Button("Try again") {
                Task { await store.load() }
            }
            .buttonStyle(.borderedProminent)
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("New recipe", systemImage: "square.and.pencil") {
                stub = .newRecipe
            }
            Button("Import", systemImage: "square.and.arrow.down") {
                stub = .importRecipe
            }
            Button("Folders", systemImage: "folder") {
                stub = .folders
            }
            Menu("Profile", systemImage: "person.crop.circle") {
                Button("Profile") { stub = .profile }
                Button("Sign out", role: .destructive) {
                    Task {
                        GIDSignIn.sharedInstance.signOut()
                        try? await supabase.auth.signOut()
                    }
                }
            }
        }
    }
}

private struct RecipeRow: View {
    let recipe: Recipe

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 10)
                .fill(.quaternary)
                .frame(width: 64, height: 64)
                .overlay {
                    Image(systemName: "fork.knife")
                        .foregroundStyle(.secondary)
                }

            VStack(alignment: .leading, spacing: 6) {
                Text(recipe.displayTitle)
                    .font(.headline)

                HStack(spacing: 8) {
                    if recipe.status == .draft {
                        Text("Draft")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.orange.opacity(0.15), in: Capsule())
                            .foregroundStyle(.orange)
                    }

                    Label(folderText, systemImage: "folder")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var folderText: String {
        switch recipe.folderCount {
        case 0: "No folders"
        case 1: "1 folder"
        default: "\(recipe.folderCount) folders"
        }
    }
}

private enum LibraryStub: String, Identifiable {
    case newRecipe
    case importRecipe
    case folders
    case profile

    var id: String { rawValue }

    var title: String {
        switch self {
        case .newRecipe: "New recipe"
        case .importRecipe: "Import"
        case .folders: "Folders"
        case .profile: "Profile"
        }
    }

    var systemImage: String {
        switch self {
        case .newRecipe: "square.and.pencil"
        case .importRecipe: "square.and.arrow.down"
        case .folders: "folder"
        case .profile: "person.crop.circle"
        }
    }

    var description: String {
        switch self {
        case .newRecipe: "Recipe editing is coming next."
        case .importRecipe: "Recipe imports are coming later."
        case .folders: "Folder management is coming later."
        case .profile: "Profile settings are coming later."
        }
    }
}
