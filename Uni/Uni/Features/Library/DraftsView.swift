import SwiftUI

struct DraftPreviewButton: View {
    let drafts: [Recipe]
    let coverRefreshID: (UUID) -> UUID
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: UniSpace.s3) {
                Text("Drafts")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(UniColor.ink3)

                preview
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Drafts, \(drafts.count)")
        .accessibilityAddTraits(.isButton)
    }

    private var preview: some View {
        Grid(horizontalSpacing: 1, verticalSpacing: 1) {
            GridRow {
                cell(at: 0)
                cell(at: 1)
            }
            GridRow {
                cell(at: 2)
                cell(at: 3)
            }
        }
        .frame(width: 76, height: 76)
        .background(UniColor.surfaceWarm2)
        .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))
        .overlay {
            RoundedRectangle(cornerRadius: UniRadius.md)
                .strokeBorder(UniColor.terracotta, lineWidth: 2)
        }
        .overlay(alignment: .topTrailing) {
            Text("\(drafts.count)")
                .font(.caption2.bold())
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .frame(minHeight: 22)
                .background(UniColor.terracotta, in: Capsule())
                .offset(x: 8, y: -8)
        }
    }

    @ViewBuilder
    private func cell(at index: Int) -> some View {
        if drafts.indices.contains(index) {
            let draft = drafts[index]
            RecipeCoverImage(
                path: draft.coverPath,
                refreshID: coverRefreshID(draft.id),
                placeholderTitle: draft.displayTitle,
                placeholderAspectRatio: 1
            )
            .frame(width: 37.5, height: 37.5)
            .clipped()
        } else {
            UniColor.surfaceWarm2
                .frame(width: 37.5, height: 37.5)
        }
    }
}

struct DraftsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draftToDelete: Recipe?
    @State private var isDeleting = false
    @State private var errorMessage: String?

    let store: RecipeStore

    var body: some View {
        NavigationStack {
            Group {
                if drafts.isEmpty {
                    ContentUnavailableView(
                        "No Drafts",
                        systemImage: "square.and.pencil",
                        description: Text("Recipes you save as drafts will appear here.")
                    )
                } else {
                    ScrollView {
                        MasonryLayout {
                            ForEach(drafts) { draft in
                                draftTile(draft)
                            }
                        }
                        .padding(.horizontal, GalleryLayoutMetrics.bezel)
                        .padding(.vertical, UniSpace.s4)
                    }
                }
            }
            .navigationTitle("Drafts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                UniToolbarItem(placement: .cancellationAction) {
                    UniIconButton(
                        "Close drafts",
                        systemImage: "chevron.down",
                        size: .navigation,
                        tint: UniColor.ink1
                    ) {
                        dismiss()
                    }
                }
            }
            .overlay {
                if isDeleting {
                    ProgressView()
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .confirmationDialog(
                "Delete \(draftToDelete?.displayTitle ?? "draft")?",
                isPresented: showsDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete Draft", role: .destructive) {
                    if let draftToDelete {
                        Task { await delete(draftToDelete) }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This cannot be undone.")
            }
            .alert("Couldn’t Delete Draft", isPresented: showsError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "The draft could not be deleted.")
            }
        }
    }

    private var drafts: [Recipe] {
        store.recipes.filter { $0.status == .draft }
    }

    private func draftTile(_ draft: Recipe) -> some View {
        VStack(alignment: .leading, spacing: UniSpace.s2) {
            ZStack(alignment: .bottomTrailing) {
                editorLink(for: draft) {
                    RecipeCoverImage(
                        path: draft.coverPath,
                        refreshID: store.coverRefreshID(for: draft.id),
                        contentMode: .fit,
                        placeholderTitle: draft.displayTitle,
                        placeholderAspectRatio: 1
                    )
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))
                }
                .accessibilityLabel(draft.displayTitle)

                Button(role: .destructive) { draftToDelete = draft } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .background(.regularMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .padding(UniSpace.s2)
                .accessibilityLabel("Delete \(draft.displayTitle)")
            }

            editorLink(for: draft) {
                Text(draft.displayTitle)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(UniColor.ink1)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityHidden(true)
        }
    }

    private func editorLink<Label: View>(
        for draft: Recipe,
        @ViewBuilder label: () -> Label
    ) -> some View {
        NavigationLink {
            RecipeEditorView(store: store, recipe: draft)
        } label: {
            label().contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var showsDeleteConfirmation: Binding<Bool> {
        Binding(
            get: { draftToDelete != nil },
            set: { if !$0 { draftToDelete = nil } }
        )
    }

    private var showsError: Binding<Bool> {
        Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )
    }

    private func delete(_ draft: Recipe) async {
        isDeleting = true
        defer {
            isDeleting = false
            draftToDelete = nil
        }
        do {
            try await store.delete(draft)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
