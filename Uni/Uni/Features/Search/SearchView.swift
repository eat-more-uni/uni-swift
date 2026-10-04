import SwiftUI
import UIKit

struct BackspaceTextField: UIViewRepresentable {
    @Binding var text: String
    let focus: FocusState<Bool>.Binding
    let placeholder: String
    let onDeleteBackward: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> BackspaceAwareTextField {
        let field = BackspaceAwareTextField()
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.borderStyle = .none
        field.font = .preferredFont(forTextStyle: .body)
        field.textColor = .label
        field.placeholder = placeholder
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateUIView(_ field: BackspaceAwareTextField, context: Context) {
        context.coordinator.parent = self
        field.text = text
        field.placeholder = placeholder
        field.onDeleteBackward = onDeleteBackward
        if focus.wrappedValue, !field.isFirstResponder {
            field.becomeFirstResponder()
        } else if !focus.wrappedValue, field.isFirstResponder {
            field.resignFirstResponder()
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: BackspaceTextField

        init(_ parent: BackspaceTextField) {
            self.parent = parent
        }

        @objc func changed(_ field: UITextField) {
            parent.text = field.text ?? ""
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            parent.focus.wrappedValue = true
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            parent.focus.wrappedValue = false
        }
    }
}

final class BackspaceAwareTextField: UITextField {
    var onDeleteBackward: (() -> Void)?

    override func deleteBackward() {
        if text?.isEmpty != false {
            onDeleteBackward?()
        }
        super.deleteBackward()
    }
}

nonisolated enum KitchenSearch {
    struct RecipeResult: Identifiable {
        let recipe: Recipe
        let reason: String

        var id: Recipe.ID { recipe.id }
    }

    static func recipes(
        matching query: String,
        tags selectedTags: [String] = [],
        in recipes: [Recipe]
    ) -> [RecipeResult] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty || !selectedTags.isEmpty else { return [] }

        return recipes.compactMap { recipe in
            guard recipe.status == .published,
                  selectedTags.allSatisfy({ selected in
                      recipe.tags.contains {
                          $0.caseInsensitiveCompare(selected) == .orderedSame
                      }
                  })
            else { return nil }

            if query.isEmpty {
                let spelling = selectedTags.compactMap { selected in
                    recipe.tags.first { $0.caseInsensitiveCompare(selected) == .orderedSame }
                }
                return RecipeResult(recipe: recipe, reason: "Tag · \(spelling.joined(separator: ", "))")
            }
            if recipe.title.localizedCaseInsensitiveContains(query) {
                return RecipeResult(recipe: recipe, reason: "Title match")
            }
            if let tag = recipe.tags.first(where: { $0.localizedCaseInsensitiveContains(query) }) {
                return RecipeResult(recipe: recipe, reason: "Tag · \(tag)")
            }
            if let ingredient = recipe.ingredients.first(where: {
                $0.text.localizedCaseInsensitiveContains(query)
            }) {
                return RecipeResult(recipe: recipe, reason: "Ingredient · \(ingredient.text)")
            }
            return nil
        }
    }
}

struct KitchenSearchDropdown: View {
    let query: String
    let selectedTags: [String]
    let recipes: [Recipe]
    let availableTags: [String]
    let coverRefreshID: (UUID) -> UUID
    let selectTag: (String) -> Void
    let openRecipe: (Recipe) -> Void

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var tagSuggestions: [String] {
        guard !trimmedQuery.isEmpty else { return [] }
        return availableTags.filter { tag in
            !selectedTags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
                && tag.range(
                    of: trimmedQuery,
                    options: [.caseInsensitive, .diacriticInsensitive, .anchored]
                ) != nil
        }
    }

    private var results: [KitchenSearch.RecipeResult] {
        KitchenSearch.recipes(matching: trimmedQuery, tags: selectedTags, in: recipes)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s3) {
            if trimmedQuery.isEmpty, selectedTags.isEmpty {
                yourTags
            } else {
                if !tagSuggestions.isEmpty {
                    suggestions
                    Rectangle()
                        .fill(UniColor.hairline)
                        .frame(height: 1)
                }
                resultList
            }
        }
        .padding(UniSpace.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.lg))
        .overlay {
            RoundedRectangle(cornerRadius: UniRadius.lg)
                .strokeBorder(UniColor.hairlineStrong, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.12), radius: 18, y: 8)
    }

    private var yourTags: some View {
        VStack(alignment: .leading, spacing: UniSpace.s2) {
            Text("Your tags")
                .uniText(UniFont.overline)
            if availableTags.isEmpty {
                Text("Search titles, ingredients, and tags in your kitchen.")
                    .uniText(UniFont.bodySmall)
                    .foregroundStyle(UniColor.ink3)
            } else {
                TagFlowLayout {
                    ForEach(availableTags, id: \.self) { tag in
                        UniTagChip(title: tag, isSelected: false) { selectTag(tag) }
                    }
                }
            }
        }
        .padding(.vertical, UniSpace.s1)
    }

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: UniSpace.s2) {
            Text("Tags")
                .uniText(UniFont.overline)
            TagFlowLayout {
                ForEach(tagSuggestions, id: \.self) { tag in
                    UniTagChip(title: tag, isSelected: false) { selectTag(tag) }
                }
            }
        }
    }

    @ViewBuilder
    private var resultList: some View {
        if results.isEmpty {
            noMatches
        } else {
            VStack(alignment: .leading, spacing: UniSpace.s2) {
                Text(count(results.count, singular: "recipe"))
                    .uniText(UniFont.meta)
                    .foregroundStyle(UniColor.ink3)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(results) { result in
                            recipeRow(result)
                        }
                    }
                }
                .frame(maxHeight: 340)
            }
        }
    }

    private func recipeRow(_ result: KitchenSearch.RecipeResult) -> some View {
        Button { openRecipe(result.recipe) } label: {
            HStack(spacing: UniSpace.s3) {
                RecipeCoverImage(
                    path: result.recipe.coverPath,
                    refreshID: coverRefreshID(result.recipe.id)
                )
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: UniRadius.md))

                VStack(alignment: .leading, spacing: UniSpace.s1) {
                    Text(result.recipe.displayTitle)
                        .uniText(UniFont.rowTitle)
                        .foregroundStyle(UniColor.ink1)
                        .lineLimit(1)
                    Text(result.reason)
                        .uniText(UniFont.meta)
                        .foregroundStyle(UniColor.terracottaInk)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, UniSpace.s2)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                Rectangle().fill(UniColor.hairline).frame(height: 1)
            }
        }
        .buttonStyle(.plain)
    }

    private var noMatches: some View {
        VStack(spacing: UniSpace.s2) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(UniColor.gray)
            Text("No matching recipes")
                .uniText(UniFont.title2)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, UniSpace.s5)
        .frame(maxWidth: .infinity)
    }

    private func count(_ value: Int, singular: String) -> String {
        "\(value) \(value == 1 ? singular : singular + "s")"
    }
}
