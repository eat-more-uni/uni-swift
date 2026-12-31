#if DEBUG
import SwiftUI

/// Every token and component in the design system, on sample data, in light
/// or dark. Debug builds only; reached from Profile.
struct ComponentCatalog: View {
    @State private var scheme: ColorScheme = .dark
    @State private var showsBottomPanel = false
    @State private var showsTopPanel = false
    @State private var selection = SelectionState<Int>(isActive: true, selected: [1])
    @State private var tag = 0
    @State private var segment = 0
    @State private var showsActionPanel = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UniSpace.s8) {
                Picker("Appearance", selection: $scheme) {
                    Text("Light").tag(ColorScheme.light)
                    Text("Dark").tag(ColorScheme.dark)
                }
                .pickerStyle(.segmented)

                colors
                type
                buttons
                panels
                selectionBar
                pageFooter
                emptyState
                cards
                chips
            }
            .padding(UniSpace.s4)
        }
        .background(UniColor.canvas)
        .environment(\.colorScheme, scheme)
        .navigationTitle("Component catalog")
        .navigationBarTitleDisplayMode(.inline)
        .uniConfirm(
            isPresented: $showsBottomPanel,
            title: "Remove from this folder?",
            message: "The recipe will stay in your collection.",
            choice: .confirm("Remove") {}
        )
        .uniPanel(isPresented: $showsActionPanel) { dismiss in
            UniPanelActionList(actions: [
                UniPanelAction("Edit", action: dismiss),
                UniPanelAction("Delete", role: .destructive, action: dismiss),
            ])
        }
        .uniConfirm(
            isPresented: $showsTopPanel,
            edge: .top,
            title: "Delete this folder?",
            message: "Recipes will not be deleted.",
            choice: .destructive("Delete") {}
        )
    }

    private var colors: some View {
        section("Color roles") {
            let roles: [(String, Color)] = [
                ("action", UniColor.action),
                ("active", UniColor.active),
                ("selected", UniColor.selected),
                ("selectedInk", UniColor.selectedInk),
                ("destructive", UniColor.destructive),
                ("ingredientChip", UniColor.ingredientChip),
                ("timerChip", UniColor.timerChip),
                ("ink3", UniColor.ink3),
                ("gray", UniColor.gray),
                ("surfaceWarm2", UniColor.surfaceWarm2),
            ]
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 80))], alignment: .leading) {
                ForEach(roles, id: \.0) { name, color in
                    VStack(alignment: .leading, spacing: UniSpace.s1) {
                        RoundedRectangle(cornerRadius: UniRadius.sm)
                            .fill(color)
                            .frame(height: 40)
                        Text(name).uniText(UniFont.meta)
                    }
                }
            }
        }
    }

    private var type: some View {
        section("Type") {
            let styles: [(String, UniTextStyle)] = [
                ("section", UniFont.section),
                ("title1", UniFont.title1),
                ("title2", UniFont.title2),
                ("sheetTitle", UniFont.sheetTitle),
                ("body", UniFont.body),
                ("bodySmall", UniFont.bodySmall),
                ("label", UniFont.label),
                ("rowTitle", UniFont.rowTitle),
                ("cardTitle", UniFont.cardTitle),
                ("cardMeta", UniFont.cardMeta),
                ("meta", UniFont.meta),
                ("button", UniFont.button),
                ("buttonSmall", UniFont.buttonSmall),
                ("buttonPlain", UniFont.buttonPlain),
                ("tag", UniFont.tag),
                ("dockLabel", UniFont.dockLabel),
                ("badge", UniFont.badge),
                ("overline", UniFont.overline),
            ]
            ForEach(styles, id: \.0) { name, style in
                Text(name).uniText(style)
            }
        }
    }

    private var buttons: some View {
        section("Buttons") {
            HStack(spacing: UniSpace.s3) {
                UniIconButton("Compact", systemImage: "plus", size: .compact) {}
                UniIconButton("Navigation", systemImage: "chevron.left", size: .navigation) {}
                UniIconButton("Regular", systemImage: "plus") {}
                UniIconMenu("Menu", systemImage: "ellipsis") { Button("Item") {} }
                UniFloatingButton("Floating", systemImage: "bookmark") {}
                UniFloatingButton("Options", action: {}) { UniOptionsGlyph() }
            }
            HStack(spacing: UniSpace.s3) {
                UniTextButton("Plain") {}
                UniTextButton("Filled", tint: UniColor.selected, style: .filled) {}
                UniTextButton("Delete", tint: UniColor.destructive) {}
            }
            HStack(spacing: UniSpace.s3) {
                UniLabeledIconButton(title: "Auto", systemImage: "wand.and.stars") {}
                UniLabeledIconButton(title: "Ingredient", systemImage: "carrot.fill") {}
                UniLabeledIconButton(title: "Timer", systemImage: "timer") {}
            }
            HStack(spacing: UniSpace.s3) {
                UniWideButton("Confirm", tint: UniColor.selected) {}
                UniWideButton("Cancel", tint: UniColor.gray, style: .plain) {}
            }
            UniWideButton("Delete", tint: UniColor.destructive, style: .plain) {}
            HStack(spacing: UniSpace.s2) {
                ForEach(0..<3) { index in
                    UniTagChip(title: ["All", "Fast", "Saved"][index], isSelected: tag == index) {
                        tag = index
                    }
                }
            }
            UniSegmentedPicker(
                options: [0, 1],
                selection: $segment,
                title: { ["Ingredients", "Instructions"][$0] },
                count: { [9, 6][$0] }
            )
        }
    }

    private var panels: some View {
        section("Panels") {
            HStack(spacing: UniSpace.s3) {
                UniWideButton("Bottom panel", tint: UniColor.action, style: .plain) {
                    showsBottomPanel = true
                }
                UniWideButton("Top panel", tint: UniColor.action, style: .plain) {
                    showsTopPanel = true
                }
                UniWideButton("Actions", tint: UniColor.action, style: .plain) {
                    showsActionPanel = true
                }
            }
        }
    }

    private var selectionBar: some View {
        section("Selection bar") {
            SelectionBar(summary: selection.summary(noun: "recipes"), onClose: {}) {
                Text("Folder").uniText(UniFont.section)
            } trailing: {
                SelectAllButton(selection: $selection, ids: [1, 2, 3])
            }
            .padding(.horizontal, -UniSpace.s4)
        }
    }

    private static func footerState(_ phase: KitchenQueryState.Phase) -> KitchenQueryState {
        var state = KitchenQueryState(ownerID: UUID(), query: KitchenQuery(), ids: [])
        state.phase = phase
        return state
    }

    private var pageFooter: some View {
        section("Page footer") {
            KitchenPageFooter(state: Self.footerState(.loading), loadMore: {}, retry: {})
            KitchenPageFooter(state: Self.footerState(.failed(.offline)), loadMore: {}, retry: {})
        }
    }

    private var emptyState: some View {
        section("Empty state") {
            Color.clear
                .frame(height: 1)
                .uniEmptyState(
                    UniEmptyState(
                        title: "No recipes yet",
                        message: "Create a recipe to start your kitchen.",
                        systemImage: "book.closed",
                        action: .init(title: "New recipe") {}
                    ),
                    when: true
                )
        }
    }

    private var cards: some View {
        section("Recipes and folders") {
            HStack(alignment: .top, spacing: GalleryLayoutMetrics.columnSpacing) {
                RecipeCard(recipe: .catalogSample, coverRefreshID: UUID())
                RecipeCard(recipe: .catalogSample, coverRefreshID: UUID()) {
                    RecipeSelectionAccessory(isSelected: true)
                }
            }
            RecipeCardRow(recipe: .catalogSample, coverRefreshID: UUID())
                .padding(.horizontal, -UniSpace.s4)
            HStack(alignment: .top, spacing: UniSpace.s4) {
                FolderTile(
                    folder: .catalogSample,
                    recipes: [.catalogSample],
                    coverRefreshID: { _ in UUID() }
                ) { _ in }
                NewFolderTile {}
            }
            FolderTile(
                folder: .catalogSample,
                recipes: [.catalogSample],
                shape: .landscape,
                coverRefreshID: { _ in UUID() }
            ) { _ in }
            FolderTile(
                folder: .catalogSample,
                recipes: [],
                showsUnknownCount: false,
                coverRefreshID: { _ in UUID() }
            ) { _ in }
        }
    }

    private var chips: some View {
        section("Chip text") {
            let text = "Toast the bread, then rest 5–10 minutes before adding the butter."
            UniChipText(text: text, spans: [
                span("bread", .ingredient, in: text),
                span("5–10 minutes", .timer, in: text),
                span("butter", .ingredient, in: text),
            ]) { _, _ in }
        }
    }

    private func span(_ title: String, _ kind: UniChip.Kind, in text: String) -> UniChipSpan {
        UniChipSpan(
            chip: UniChip(id: UUID(), kind: kind, title: title),
            range: (text as NSString).range(of: title)
        )
    }

    private func section<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: UniSpace.s3) {
            Text(title).uniText(UniFont.overline)
            content()
        }
    }
}

private extension Recipe {
    static let catalogSample: Recipe = try! JSONDecoder().decode(
        Recipe.self,
        from: Data(#"""
        {"id":"00000000-0000-0000-0000-0000000000C1","user_id":"00000000-0000-0000-0000-000000000002",
         "title":"Sample braised pork","source_url":"https://www.example.com/pork","source_name":null,
         "notes":null,"cover_path":null,"status":"published","version":1,
         "created_at":"2026-10-01T00:00:00Z","updated_at":"2026-10-01T00:00:00Z",
         "ingredients":[],"instructions":[],
         "recipe_folders":[{"folder_id":"00000000-0000-0000-0000-0000000000F1"}]}
        """#.utf8)
    )
}

private extension Folder {
    static let catalogSample: Folder = try! JSONDecoder().decode(
        Folder.self,
        from: Data(#"""
        {"id":"00000000-0000-0000-0000-0000000000F1","user_id":"00000000-0000-0000-0000-000000000002",
         "name":"Weeknights","created_at":"2026-10-01T00:00:00Z"}
        """#.utf8)
    )
}
#endif
