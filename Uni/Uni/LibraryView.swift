import GoogleSignIn
import Supabase
import SwiftUI

struct LibraryView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "Library",
                systemImage: "book.closed",
                description: Text("Your recipes will appear here.")
            )
            .toolbar {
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
