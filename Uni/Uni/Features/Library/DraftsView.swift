import SwiftUI

struct DraftPreviewButton: View {
    let drafts: [Recipe]
    let coverRefreshID: (UUID) -> UUID
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: UniSpace.s3) {
                Text("Drafts")
                    .uniText(UniFont.meta)

                preview
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Drafts, \(drafts.count)")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("library-drafts")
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
                .strokeBorder(UniColor.active, lineWidth: 2)
        }
        .overlay(alignment: .topTrailing) {
            Text("\(drafts.count)")
                .font(UniFont.badge.font)
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .frame(minHeight: 22)
                .background(UniColor.active, in: Capsule())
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
    @State private var editingDraftID: Recipe.ID?
    @State private var isDeleting = false
    @State private var errorMessage: String?
    @State private var slot = UUID()

    let store: RecipeStore

    var body: some View {
        NavigationStack {
            ScrollView {
                MasonryLayout {
                    ForEach(drafts) { draft in
                        draftTile(draft)
                    }
                }
                .padding(.horizontal, GalleryLayoutMetrics.bezel)
                .padding(.vertical, UniSpace.s4)
                KitchenPageFooter(
                    state: store.kitchenState(in: slot),
                    loadMore: { store.loadMoreKitchenRecipes(in: slot) },
                    retry: { store.retryKitchenQuery(in: slot) }
                )
            }
            .uniEmptyState(
                UniEmptyState(
                    title: "No drafts",
                    message: "Recipes you save as drafts will appear here.",
                    systemImage: "square.and.pencil"
                ),
                when: store.kitchenState(in: slot)?.isSettledEmpty == true
            )
            .task { store.startKitchenQuery(KitchenQuery(status: .draft), in: slot) }
            .onDisappear { store.endKitchenQuery(in: slot) }
            .refreshable { await store.refreshKitchenQuery(in: slot)?.value }
            .navigationDestination(item: $editingDraftID) { id in
                if let draft = store.loadedRecipe(id: id) {
                    RecipeEditorView(store: store, recipe: draft)
                }
            }
            .navigationTitle("Drafts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                UniToolbarItem(placement: .cancellationAction) {
                    UniIconButton(
                        "Close drafts",
                        systemImage: "chevron.down",
                        size: .navigation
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
            .alert(
                "Delete \(draftToDelete?.displayTitle ?? "draft")?",
                isPresented: showsDeleteConfirmation,
                presenting: draftToDelete
            ) { draft in
                Button("Delete Draft", role: .destructive) {
                    Task { await delete(draft) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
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
        store.kitchenRecipes(in: slot)
    }

    /// Tapping a draft opens it in the editor; the trash button on its
    /// cover deletes it.
    private func draftTile(_ draft: Recipe) -> some View {
        RecipeCard(recipe: draft, coverRefreshID: store.coverRefreshID(for: draft.id)) {
            UniFloatingButton("Delete \(draft.displayTitle)", systemImage: "trash") {
                draftToDelete = draft
            }
            .padding(UniSpace.s1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .onTapGesture { editingDraftID = draft.id }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(draft.displayTitle)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("draft-recipe-\(draft.id)")
        .accessibilityAction { editingDraftID = draft.id }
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
