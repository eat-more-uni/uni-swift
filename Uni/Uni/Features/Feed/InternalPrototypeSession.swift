import Foundation

nonisolated struct InternalPrototypeDraft: Equatable {
    struct Evidence: Equatable {
        enum Kind: Equatable { case photo, audio, video }
        let kind: Kind
        let text: String
    }

    var title = ""
    var ingredients = ""
    var instructions = ""
    var evidence: Evidence?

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
        parse(text, evidence: nil)
    }

    static func fromMediaText(_ text: String, kind: Evidence.Kind) -> Self? {
        let source = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { return nil }
        let evidence = Evidence(kind: kind, text: source)
        // Spoken paragraphs are evidence, not reliably classified recipe fields.
        return kind == .photo ? parse(source, evidence: evidence) : Self(evidence: evidence)
    }

    private static func parse(_ text: String, evidence: Evidence?) -> Self {
        enum Section { case title, ingredients, instructions }
        var section = Section.title
        var title: [String] = []
        var ingredients: [String] = []
        var instructions: [String] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            let heading = parts.first?.trimmingCharacters(in: .whitespaces).lowercased()
            let next: Section
            switch heading {
            case "ingredients": next = .ingredients
            case "instructions", "directions", "steps": next = .instructions
            default:
                switch section {
                case .title: title.append(line)
                case .ingredients: ingredients.append(line)
                case .instructions: instructions.append(line)
                }
                continue
            }
            section = next
            if parts.count == 2 {
                let inline = parts[1].trimmingCharacters(in: .whitespaces)
                if !inline.isEmpty {
                    if next == .ingredients { ingredients.append(inline) }
                    else { instructions.append(inline) }
                }
            }
        }
        return Self(
            title: evidence != nil && (section == .title || title.count != 1)
                ? "" : title.joined(separator: " "),
            ingredients: ingredients.joined(separator: "\n"),
            instructions: instructions.joined(separator: "\n"),
            evidence: evidence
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
