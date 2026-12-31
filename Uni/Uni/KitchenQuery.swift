import Foundation

nonisolated enum KitchenSearchKey {
    static func make(_ text: String) -> String {
        text.decomposedStringWithCanonicalMapping
            .components(separatedBy: "ı")
            .map {
                $0.replacingOccurrences(of: "ẞ", with: "ß", options: .literal)
                    .uppercased().lowercased()
                    .replacingOccurrences(of: "ς", with: "σ", options: .literal)
            }
            .joined(separator: "ı")
            .precomposedStringWithCanonicalMapping
    }

    static func trim(_ text: String) -> String {
        let scalars = text.unicodeScalars
        guard let first = scalars.firstIndex(where: { !$0.properties.isWhitespace }),
              let last = scalars.lastIndex(where: { !$0.properties.isWhitespace }) else { return "" }
        return String(scalars[first...last])
    }
}

nonisolated struct KitchenQuery: Hashable {
    enum Sort: Hashable {
        case recentlyUpdated
    }

    let status: RecipeStatus
    let folderID: UUID?
    let search: String
    let tags: [String]
    let searchKey: String
    let tagKeys: [String]
    let sort: Sort

    init(
        status: RecipeStatus = .published,
        folderID: UUID? = nil,
        search: String = "",
        tags: [String] = [],
        sort: Sort = .recentlyUpdated
    ) {
        self.status = status
        self.folderID = folderID
        self.search = KitchenSearchKey.trim(search)
        self.tags = tags
        searchKey = KitchenSearchKey.make(self.search)
        tagKeys = Set(tags.map(KitchenSearchKey.make)).sorted()
        self.sort = sort
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.status == rhs.status && lhs.folderID == rhs.folderID && lhs.searchKey == rhs.searchKey
            && lhs.tagKeys == rhs.tagKeys && lhs.sort == rhs.sort
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(status)
        hasher.combine(folderID)
        hasher.combine(searchKey)
        hasher.combine(tagKeys)
        hasher.combine(sort)
    }

    func matches(_ recipe: Recipe) -> Bool {
        guard recipe.status == status,
              folderID.map(recipe.folderIDs.contains) ?? true else { return false }
        let tags = recipe.tags.map(KitchenSearchKey.make)
        guard tagKeys.allSatisfy(tags.contains) else { return false }
        guard !searchKey.isEmpty else { return true }
        func contains(_ key: String) -> Bool {
            key.range(of: searchKey, options: .literal) != nil
        }
        return contains(KitchenSearchKey.make(recipe.title)) || tags.contains(where: contains)
            || recipe.ingredients.contains { contains(KitchenSearchKey.make($0.text)) }
    }
}

nonisolated struct KitchenCursor: Decodable, Equatable {
    let updatedAt: String
    let id: UUID

    private enum CodingKeys: String, CodingKey {
        case updatedAt = "updated_at"
        case id
    }
}

nonisolated struct KitchenPage: Decodable {
    let recipes: [Recipe]
    let nextCursor: KitchenCursor?

    private enum CodingKeys: String, CodingKey {
        case recipes
        case nextCursor = "next_cursor"
    }
}

nonisolated struct KitchenSummary: Decodable, Equatable {
    struct Tag: Decodable, Equatable, Identifiable {
        let name: String
        let recipeCount: Int
        var id: String { KitchenSearchKey.make(name) }

        private enum CodingKeys: String, CodingKey {
            case name
            case recipeCount = "recipe_count"
        }
    }

    struct Folder: Decodable, Equatable, Identifiable {
        let id: UUID
        let name: String
        let recipeCount: Int

        private enum CodingKeys: String, CodingKey {
            case id, name
            case recipeCount = "recipe_count"
        }
    }

    let tags: [Tag]
    let folders: [Folder]
}

nonisolated struct KitchenRequest: Encodable {
    let query: KitchenQuery
    var cursor: KitchenCursor? = nil

    private enum CodingKeys: String, CodingKey {
        case status = "recipe_status"
        case folderID = "folder_id"
        case search = "search_text"
        case tags = "selected_tags"
        case beforeUpdatedAt = "before_updated_at"
        case beforeID = "before_id"
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(query.status, forKey: .status)
        try values.encodeIfPresent(query.folderID, forKey: .folderID)
        try values.encode(query.search, forKey: .search)
        try values.encode(query.tags, forKey: .tags)
        try values.encodeIfPresent(cursor?.updatedAt, forKey: .beforeUpdatedAt)
        try values.encodeIfPresent(cursor?.id, forKey: .beforeID)
    }
}

nonisolated struct KitchenQueryState {
    enum Phase {
        case loading
        case ready
        case failed(RecipeError)
        case idle
    }

    let ownerID: UUID
    let query: KitchenQuery
    var ids: [UUID]
    var phase: Phase = .idle
    var summary: KitchenSummary?
    private(set) var cursor: KitchenCursor?
    private(set) var hasNext = true
    private var confirmed: Set<UUID> = []

    init(ownerID: UUID, query: KitchenQuery, ids: [UUID]) {
        self.ownerID = ownerID
        self.query = query
        self.ids = ids
    }

    mutating func accept(_ page: KitchenPage) {
        var visible = Set(ids)
        for recipe in page.recipes {
            confirmed.insert(recipe.id)
            if visible.insert(recipe.id).inserted { ids.append(recipe.id) }
        }
        cursor = page.nextCursor
        hasNext = cursor != nil
        if !hasNext { ids.removeAll { !confirmed.contains($0) } }
        phase = .ready
    }

    mutating func restart() {
        cursor = nil
        hasNext = true
        confirmed.removeAll()
        phase = .idle
    }

    func folderCount(_ id: UUID, loaded: Int) -> Int? {
        if let count = summary?.folders.first(where: { $0.id == id })?.recipeCount { return count }
        guard case .ready = phase else { return nil }
        return loaded
    }
}
