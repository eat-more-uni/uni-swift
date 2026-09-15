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
                description: "Recipe imports are coming later."
            )
            .tabItem {
                Label("Import", systemImage: "square.and.arrow.down")
            }
            .tag(AppTab.importRecipe)

            PlaceholderView(
                title: "Folders",
                systemImage: "folder",
                description: "Folder management is coming later."
            )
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

    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                title,
                systemImage: systemImage,
                description: Text(description)
            )
            .navigationTitle(title)
        }
    }
}

private struct ProfileView: View {
    var body: some View {
        NavigationStack {
            List {
                Button("Sign out", role: .destructive) {
                    Task {
                        GIDSignIn.sharedInstance.signOut()
                        try? await supabase.auth.signOut()
                    }
                }
            }
            .navigationTitle("Profile")
        }
    }
}
