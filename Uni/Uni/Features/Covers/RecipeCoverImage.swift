import Supabase
import SwiftUI

struct RecipeCoverImage: View {
    let path: String?
    let refreshID: UUID

    @State private var signedURL: URL?

    var body: some View {
        ZStack {
            placeholder

            if let signedURL {
                AsyncImage(url: signedURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .empty:
                        ProgressView()
                    case .failure:
                        placeholder
                    @unknown default:
                        placeholder
                    }
                }
            } else if path != nil {
                ProgressView()
            }
        }
        .clipped()
        .task(id: Request(path: path, refreshID: refreshID)) {
            signedURL = nil
            guard let path else { return }
            signedURL = try? await supabase.storage
                .from("recipe-covers")
                .createSignedURL(
                    path: path,
                    expiresIn: 3_600,
                    cacheNonce: refreshID.uuidString
                )
        }
        .accessibilityLabel(path == nil ? "Cover image placeholder" : "Recipe cover image")
    }

    private var placeholder: some View {
        ZStack {
            Color.secondary.opacity(0.12)
            Image(systemName: "fork.knife")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
        }
    }
}

private struct Request: Equatable {
    let path: String?
    let refreshID: UUID
}
