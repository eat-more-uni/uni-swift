import Foundation

nonisolated enum RecipeStatus: String, Codable {
    case draft
    case published
}

nonisolated struct Recipe: Codable, Identifiable {
    let id: UUID
    let userID: UUID
    var title: String
    var sourceURL: String?
    var sourceName: String?
    var notes: String?
    var coverPath: String?
    var status: RecipeStatus
    var version: Int
    let createdAt: String
    var updatedAt: String
    var ingredients: [Ingredient]
    var instructions: [Instruction]
    var tags: [String]
    var folderIDs: [UUID]

    var folderCount: Int { folderIDs.count }

    /// The site a recipe came from, without "www.", or nil when it has no
    /// usable source link.
    var sourceHost: String? {
        guard let sourceURL, let host = URL(string: sourceURL)?.host() else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    var displayTitle: String {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedTitle.isEmpty ? "Untitled draft" : trimmedTitle
    }

    private struct RecipeFolder: Codable {
        let folderID: UUID

        private enum CodingKeys: String, CodingKey {
            case folderID = "folder_id"
        }
    }

    private struct RecipeTag: Codable {
        let name: String
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case title
        case sourceURL = "source_url"
        case sourceName = "source_name"
        case notes
        case coverPath = "cover_path"
        case status
        case version
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case ingredients
        case instructions
        case tags
        case recipeFolders = "recipe_folders"
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        userID = try values.decode(UUID.self, forKey: .userID)
        title = try values.decode(String.self, forKey: .title)
        sourceURL = try values.decodeIfPresent(String.self, forKey: .sourceURL)
        sourceName = try values.decodeIfPresent(String.self, forKey: .sourceName)
        notes = try values.decodeIfPresent(String.self, forKey: .notes)
        coverPath = try values.decodeIfPresent(String.self, forKey: .coverPath)
        status = try values.decode(RecipeStatus.self, forKey: .status)
        version = try values.decode(Int.self, forKey: .version)
        createdAt = try values.decode(String.self, forKey: .createdAt)
        updatedAt = try values.decode(String.self, forKey: .updatedAt)
        ingredients = try values.decodeIfPresent([Ingredient].self, forKey: .ingredients) ?? []
        instructions = try values.decodeIfPresent([Instruction].self, forKey: .instructions) ?? []
        tags = try values.decodeIfPresent([RecipeTag].self, forKey: .tags)?.map(\.name) ?? []
        folderIDs = try values.decodeIfPresent(
            [RecipeFolder].self,
            forKey: .recipeFolders
        )?.map(\.folderID) ?? []
        ingredients.sort { $0.position < $1.position }
        instructions.sort { $0.position < $1.position }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(userID, forKey: .userID)
        try values.encode(title, forKey: .title)
        try values.encodeIfPresent(sourceURL, forKey: .sourceURL)
        try values.encodeIfPresent(sourceName, forKey: .sourceName)
        try values.encodeIfPresent(notes, forKey: .notes)
        try values.encodeIfPresent(coverPath, forKey: .coverPath)
        try values.encode(status, forKey: .status)
        try values.encode(version, forKey: .version)
        try values.encode(createdAt, forKey: .createdAt)
        try values.encode(updatedAt, forKey: .updatedAt)
        try values.encode(ingredients, forKey: .ingredients)
        try values.encode(instructions, forKey: .instructions)
        try values.encode(tags.map { RecipeTag(name: $0) }, forKey: .tags)
        try values.encode(
            folderIDs.map { RecipeFolder(folderID: $0) },
            forKey: .recipeFolders
        )
    }
}

nonisolated struct Ingredient: Codable, Identifiable {
    let id: UUID
    let recipeID: UUID
    let userID: UUID
    var position: Int
    var text: String
    var quantity: String?
    var unit: String?
    var imagePath: String?

    private enum CodingKeys: String, CodingKey {
        case id
        case recipeID = "recipe_id"
        case userID = "user_id"
        case position
        case text
        case quantity
        case unit
        case imagePath = "image_path"
    }
}

nonisolated struct Instruction: Codable, Identifiable {
    let id: UUID
    let recipeID: UUID
    let userID: UUID
    var position: Int
    var text: String
    var imagePath: String?
    /// Sorted by range. Reads that don't embed them, and malformed rows,
    /// leave the instruction as plain text.
    var annotations: [InstructionAnnotation]

    private enum CodingKeys: String, CodingKey {
        case id
        case recipeID = "recipe_id"
        case userID = "user_id"
        case position
        case text
        case imagePath = "image_path"
        case annotations
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        recipeID = try values.decode(UUID.self, forKey: .recipeID)
        userID = try values.decode(UUID.self, forKey: .userID)
        position = try values.decode(Int.self, forKey: .position)
        text = try values.decode(String.self, forKey: .text)
        imagePath = try values.decodeIfPresent(String.self, forKey: .imagePath)
        annotations = ((try? values.decodeIfPresent([LossyAnnotation].self, forKey: .annotations)) ?? [])
            .compactMap(\.annotation)
    }
}

nonisolated struct Folder: Codable, Identifiable, Hashable {
    let id: UUID
    let userID: UUID
    var name: String
    let createdAt: String

    private enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case name
        case createdAt = "created_at"
    }

    var permanentKind: PermanentFolderKind? {
        PermanentFolderKind(rawValue: name.lowercased())
    }

    var isPermanent: Bool { permanentKind != nil }
}

nonisolated enum PermanentFolderKind: String, CaseIterable {
    case saved

    var name: String { rawValue.capitalized }
}

nonisolated enum FolderOrdering {
    static func visible(_ folders: [Folder]) -> [Folder] {
        sorted(folders.filter { $0.name.caseInsensitiveCompare("Draft") != .orderedSame })
    }

    static func sorted(_ folders: [Folder]) -> [Folder] {
        folders.sorted { left, right in
            if left.permanentKind == .saved, right.permanentKind != .saved {
                return false
            }
            if left.permanentKind != .saved, right.permanentKind == .saved {
                return true
            }
            return left.name.localizedCaseInsensitiveCompare(right.name) == .orderedAscending
        }
    }
}
