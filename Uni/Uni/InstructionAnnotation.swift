import Foundation

/// Structure on a span of instruction text: a link to one of the recipe's
/// ingredients, or a timer. The text itself stays plain; see
/// docs/adr/0001-structured-instruction-annotations.md.
///
/// Spans count UTF-16 code units from zero, end exclusive, the way `NSRange`
/// does. `surfaceText` repeats the span's text so a stale range shows up.
nonisolated enum InstructionAnnotation: Identifiable, Codable, Hashable {
    case ingredient(IngredientAnnotation)
    case timer(TimerAnnotation)

    var id: UUID {
        switch self {
        case let .ingredient(annotation): annotation.id
        case let .timer(annotation): annotation.id
        }
    }

    var range: NSRange {
        switch self {
        case let .ingredient(annotation): NSRange(location: annotation.startUTF16, length: annotation.lengthUTF16)
        case let .timer(annotation): NSRange(location: annotation.startUTF16, length: annotation.lengthUTF16)
        }
    }

    var surfaceText: String {
        switch self {
        case let .ingredient(annotation): annotation.surfaceText
        case let .timer(annotation): annotation.surfaceText
        }
    }

    /// The chip that stands in for the annotation's text. `detail` is what
    /// VoiceOver reads after it, like the ingredient's amount.
    func span(detail: String? = nil) -> UniChipSpan {
        let kind: UniChip.Kind = switch self {
        case .ingredient: .ingredient
        case .timer: .timer
        }
        return UniChipSpan(chip: UniChip(id: id, kind: kind, title: surfaceText, detail: detail), range: range)
    }

    /// The same annotation over the same text, `delta` code units along.
    func moved(by delta: Int) -> InstructionAnnotation {
        switch self {
        case var .ingredient(annotation):
            annotation.startUTF16 += delta
            return .ingredient(annotation)
        case var .timer(annotation):
            annotation.startUTF16 += delta
            return .timer(annotation)
        }
    }

    func overlaps(_ other: InstructionAnnotation) -> Bool {
        NSIntersectionRange(range, other.range).length > 0
    }

    /// Whether `text` still holds this annotation's surface at its range.
    func fits(_ text: String) -> Bool {
        let text = text as NSString
        guard NSMaxRange(range) <= text.length else { return false }
        return text.substring(with: range) == surfaceText
    }

    private enum Kind: String, Codable {
        case ingredient
        case timer
    }

    private enum CodingKeys: String, CodingKey {
        case kind
    }

    init(from decoder: Decoder) throws {
        switch try decoder.container(keyedBy: CodingKeys.self).decode(Kind.self, forKey: .kind) {
        case .ingredient: self = .ingredient(try IngredientAnnotation(from: decoder))
        case .timer: self = .timer(try TimerAnnotation(from: decoder))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .ingredient(annotation):
            try container.encode(Kind.ingredient, forKey: .kind)
            try annotation.encode(to: encoder)
        case let .timer(annotation):
            try container.encode(Kind.timer, forKey: .kind)
            try annotation.encode(to: encoder)
        }
    }
}

nonisolated enum AnnotationOrigin: String, Codable, Hashable {
    /// The cook marked it.
    case manual
    /// Auto annotate found it.
    case automatic
}

nonisolated struct IngredientAnnotation: Codable, Hashable {
    let id: UUID
    var origin: AnnotationOrigin
    var startUTF16: Int
    var lengthUTF16: Int
    var surfaceText: String
    var ingredientID: UUID

    private enum CodingKeys: String, CodingKey {
        case id
        case origin
        case startUTF16 = "start_utf16"
        case lengthUTF16 = "length_utf16"
        case surfaceText = "surface_text"
        case ingredientID = "ingredient_id"
    }
}

/// A fixed duration has equal minimum and maximum.
nonisolated struct TimerAnnotation: Codable, Hashable {
    let id: UUID
    var origin: AnnotationOrigin
    var startUTF16: Int
    var lengthUTF16: Int
    var surfaceText: String
    var minimumSeconds: Int
    var maximumSeconds: Int

    private enum CodingKeys: String, CodingKey {
        case id
        case origin
        case startUTF16 = "start_utf16"
        case lengthUTF16 = "length_utf16"
        case surfaceText = "surface_text"
        case minimumSeconds = "minimum_seconds"
        case maximumSeconds = "maximum_seconds"
    }
}

/// Decodes one annotation, or nothing when it's malformed, so one bad row
/// leaves its instruction as plain text instead of failing the recipe.
nonisolated struct LossyAnnotation: Decodable {
    let annotation: InstructionAnnotation?

    init(from decoder: Decoder) throws {
        annotation = try? InstructionAnnotation(from: decoder)
    }
}

/// Auto annotate's answer: new matches only, without IDs.
nonisolated struct FoundAnnotations: Decodable {
    let annotations: [FoundAnnotation]
}

/// One match Auto annotate found in an instruction.
nonisolated struct FoundAnnotation: Decodable {
    let instructionID: UUID
    let kind: String
    let startUTF16: Int
    let lengthUTF16: Int
    let surfaceText: String
    let ingredientID: UUID?
    let minimumSeconds: Int?
    let maximumSeconds: Int?

    private enum CodingKeys: String, CodingKey {
        case instructionID = "instruction_id"
        case kind
        case startUTF16 = "start_utf16"
        case lengthUTF16 = "length_utf16"
        case surfaceText = "surface_text"
        case ingredientID = "ingredient_id"
        case minimumSeconds = "minimum_seconds"
        case maximumSeconds = "maximum_seconds"
    }

    /// The match as an automatic annotation under `id`, or nil when its
    /// payload doesn't fit its kind.
    func annotation(id: UUID) -> InstructionAnnotation? {
        switch kind {
        case "ingredient":
            guard let ingredientID else { return nil }
            return .ingredient(IngredientAnnotation(
                id: id, origin: .automatic, startUTF16: startUTF16, lengthUTF16: lengthUTF16,
                surfaceText: surfaceText, ingredientID: ingredientID
            ))
        case "timer":
            guard let minimumSeconds, let maximumSeconds else { return nil }
            return .timer(TimerAnnotation(
                id: id, origin: .automatic, startUTF16: startUTF16, lengthUTF16: lengthUTF16,
                surfaceText: surfaceText, minimumSeconds: minimumSeconds, maximumSeconds: maximumSeconds
            ))
        default:
            return nil
        }
    }
}
