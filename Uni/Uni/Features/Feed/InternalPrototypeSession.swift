import Foundation

nonisolated struct InternalPrototypeDraft: Equatable {
    var title = ""
    var ingredients = ""
    var instructions = ""

    var hasContent: Bool {
        [title, ingredients, instructions].contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    static let sampleText = """
    Lemon white beans
    Ingredients:
    1 can white beans, drained
    1 tablespoon olive oil
    1/2 lemon
    Instructions:
    Warm the beans in olive oil.
    Finish with lemon juice.
    """

    /// Simple, local text intake for the preview. Never invent missing fields.
    static func parse(_ text: String) -> Self {
        enum Section { case title, ingredients, instructions }
        var section = Section.title
        var title: [String] = []
        var ingredients: [String] = []
        var instructions: [String] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            switch line.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ": ")) {
            case "ingredients": section = .ingredients
            case "instructions", "directions", "steps": section = .instructions
            default:
                switch section {
                case .title: title.append(line)
                case .ingredients: ingredients.append(line)
                case .instructions: instructions.append(line)
                }
            }
        }
        return Self(
            title: title.joined(separator: " "),
            ingredients: ingredients.joined(separator: "\n"),
            instructions: instructions.joined(separator: "\n")
        )
    }
}

/// In-memory, never mutates the real recipe store or sends photos to a backend.
nonisolated struct InternalPrototypeSession<Photo> {
    struct Post: Identifiable {
        let id: UUID
        let photo: Photo
        let caption: String
    }

    static var photoLimit: Int { 6 }
    private(set) var posts: [Post] = []
    private(set) var draft: InternalPrototypeDraft?

    var canAddPhoto: Bool { posts.count < Self.photoLimit }

    @discardableResult
    mutating func addPhoto(_ photo: Photo, caption: String) -> Bool {
        guard canAddPhoto else { return false }
        posts.insert(Post(id: UUID(), photo: photo, caption: caption.trimmingCharacters(in: .whitespacesAndNewlines)), at: 0)
        return true
    }

    @discardableResult
    mutating func keep(_ draft: InternalPrototypeDraft) -> Bool {
        guard draft.hasContent else { return false }
        self.draft = draft
        return true
    }
}
