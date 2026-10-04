import Foundation

/// How annotations follow edits to their instruction's text. Ranges are
/// UTF-16, as `NSRange` and the stored annotations count them.
nonisolated enum AnnotationRanges {
    /// The annotations after replacing `range` with text `length` code units
    /// long. An insertion at an annotation's start moves it; one strictly
    /// inside removes it; one at its end leaves it. A deletion or
    /// replacement that covers any of its characters removes it. Removing an
    /// annotation never removes text.
    static func adjust(
        _ annotations: [InstructionAnnotation],
        replacing range: NSRange,
        withLength length: Int
    ) -> [InstructionAnnotation] {
        let delta = length - range.length
        return annotations.compactMap { annotation in
            let start = annotation.range.location
            let end = NSMaxRange(annotation.range)
            if range.length == 0 {
                if range.location <= start { return annotation.moved(by: delta) }
                return range.location < end ? nil : annotation
            }
            if NSIntersectionRange(range, annotation.range).length > 0 { return nil }
            return NSMaxRange(range) <= start ? annotation.moved(by: delta) : annotation
        }
    }

    /// The single replacement that turns `old` into `new`, found by trimming
    /// their shared start and end. Nil when they're equal. Where an edit is
    /// ambiguous, as when typing a letter beside the same letter, it's placed
    /// as late as possible; editors that know the real range should pass it.
    static func edit(from old: String, to new: String) -> (range: NSRange, length: Int)? {
        let old = Array(old.utf16)
        let new = Array(new.utf16)
        guard old != new else { return nil }
        var prefix = 0
        while prefix < min(old.count, new.count), old[prefix] == new[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < min(old.count, new.count) - prefix,
              old[old.count - 1 - suffix] == new[new.count - 1 - suffix] {
            suffix += 1
        }
        return (NSRange(location: prefix, length: old.count - prefix - suffix), new.count - prefix - suffix)
    }
}

/// A timer's length: fixed when both ends are equal.
nonisolated struct TimerDuration: Equatable {
    var minimumSeconds: Int
    var maximumSeconds: Int
}

/// Reads and writes durations like "10 minutes" and "5–10 min", by the same
/// rules as the server's Auto annotate.
nonisolated enum DurationText {
    private static let unitSeconds: [String: Int] = [
        "seconds": 1, "second": 1, "secs": 1, "sec": 1, "s": 1,
        "minutes": 60, "minute": 60, "mins": 60, "min": 60, "m": 60,
        "hours": 3600, "hour": 3600, "hrs": 3600, "hr": 3600, "h": 3600,
    ]

    private static let pattern: NSRegularExpression = {
        let number = #"(\d+(?:\.\d+)?)"#
        let units = unitSeconds.keys.sorted { $0.count > $1.count }.joined(separator: "|")
        return try! NSRegularExpression(
            pattern: #"^\#(number)(?:(?:\s*[-–]\s*|\s+to\s+)\#(number))?\s*(\#(units))$"#,
            options: .caseInsensitive
        )
    }()

    /// The duration when `text` is exactly one, in whole seconds.
    static func parse(_ text: String) -> TimerDuration? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines) as NSString
        guard let match = pattern.firstMatch(in: text as String, range: NSRange(location: 0, length: text.length)),
              let factor = unitSeconds[text.substring(with: match.range(at: 3)).lowercased()],
              let minimum = Decimal(string: text.substring(with: match.range(at: 1)))
        else { return nil }
        let maximum = match.range(at: 2).location == NSNotFound
            ? minimum
            : Decimal(string: text.substring(with: match.range(at: 2))) ?? -1
        guard let low = wholeSeconds(minimum * Decimal(factor)),
              let high = wholeSeconds(maximum * Decimal(factor)),
              low > 0, high >= low
        else { return nil }
        return TimerDuration(minimumSeconds: low, maximumSeconds: high)
    }

    /// Readable text for a duration, in the largest unit both ends divide
    /// evenly: "10 minutes", "5–10 minutes", "90 seconds".
    static func format(_ duration: TimerDuration) -> String {
        let (low, high) = (duration.minimumSeconds, duration.maximumSeconds)
        let (size, unit) = [(3600, "hour"), (60, "minute"), (1, "second")]
            .first { low % $0.0 == 0 && high % $0.0 == 0 } ?? (1, "second")
        let amount = low == high ? "\(low / size)" : "\(low / size)–\(high / size)"
        return "\(amount) \(unit)\(low == high && low == size ? "" : "s")"
    }

    private static func wholeSeconds(_ value: Decimal) -> Int? {
        var value = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 0, .plain)
        return rounded == value ? NSDecimalNumber(decimal: rounded).intValue : nil
    }
}

extension RecipeEditorViewModel.EditableInstruction {
    /// Replaces text the way an editor does, moving or removing annotations
    /// by the editing rules.
    mutating func replaceText(in range: NSRange, with replacement: String) {
        let updated = (text as NSString).replacingCharacters(in: range, with: replacement)
        annotations = AnnotationRanges.adjust(annotations, replacing: range, withLength: (replacement as NSString).length)
        setTextKeepingAnnotations(updated)
    }

    /// Takes the text a chip editor shows after an edit. A chip the edit
    /// deleted takes its annotation with it; the rest move with their words.
    /// Returns whether any annotation was deleted.
    @discardableResult
    mutating func applyDisplayed(_ newText: String, spans: [UniChipSpan]) -> Bool {
        let locations = Dictionary(spans.map { ($0.chip.id, $0.range.location) }, uniquingKeysWith: { first, _ in first })
        let kept = annotations.compactMap { annotation in
            locations[annotation.id].map { annotation.moved(by: $0 - annotation.range.location) }
        }
        let deletedAny = kept.count < annotations.count
        annotations = kept
        setTextKeepingAnnotations(newText)
        return deletedAny
    }

    /// Links the selected text to an ingredient, or with only a caret,
    /// inserts the ingredient's name there and links that. Returns the
    /// linked range.
    @discardableResult
    mutating func link(ingredientID: UUID, name: String, selection: NSRange) -> NSRange {
        let target = selectOrInsert(name.trimmingCharacters(in: .whitespacesAndNewlines), at: selection)
        guard target.length > 0 else { return target }
        add(.ingredient(IngredientAnnotation(
            id: UUID(), origin: .manual, startUTF16: target.location, lengthUTF16: target.length,
            surfaceText: (text as NSString).substring(with: target), ingredientID: ingredientID
        )))
        return target
    }

    /// Times the selected text, or with only a caret, inserts readable
    /// duration text there and times that. Returns the timed range.
    @discardableResult
    mutating func addTimer(_ duration: TimerDuration, selection: NSRange) -> NSRange {
        let target = selectOrInsert(DurationText.format(duration), at: selection)
        add(.timer(TimerAnnotation(
            id: UUID(), origin: .manual, startUTF16: target.location, lengthUTF16: target.length,
            surfaceText: (text as NSString).substring(with: target),
            minimumSeconds: duration.minimumSeconds, maximumSeconds: duration.maximumSeconds
        )))
        return target
    }

    /// The duration the selected text spells out, if it's exactly one.
    func duration(in selection: NSRange) -> TimerDuration? {
        guard selection.length > 0, NSMaxRange(selection) <= (text as NSString).length else { return nil }
        return DurationText.parse((text as NSString).substring(with: selection))
    }

    /// Annotations a selection overlaps, or for a caret, the ones it sits in
    /// or at the edge of.
    func annotations(touching selection: NSRange) -> [InstructionAnnotation] {
        annotations.filter { annotation in
            if selection.length > 0 { return NSIntersectionRange(selection, annotation.range).length > 0 }
            return annotation.range.location <= selection.location && selection.location <= NSMaxRange(annotation.range)
        }
    }

    /// Unlinks what the selection touches. The text stays.
    mutating func removeAnnotations(touching selection: NSRange) {
        let touched = Set(annotations(touching: selection).map(\.id))
        annotations.removeAll { touched.contains($0.id) }
    }

    /// The selection, or with only a caret, `insertion` typed there with a
    /// space either side where a neighboring word would otherwise touch it.
    private mutating func selectOrInsert(_ insertion: String, at selection: NSRange) -> NSRange {
        guard selection.length == 0 else { return selection }
        let text = self.text as NSString
        let before = selection.location > 0 ? text.substring(with: NSRange(location: selection.location - 1, length: 1)) : nil
        let after = selection.location < text.length ? text.substring(with: NSRange(location: selection.location, length: 1)) : nil
        let leading = before.map { !Self.isSpace($0) } ?? false
        let trailing = after.map { !Self.isSpace($0) && !Self.closesPhrase($0) } ?? false
        replaceText(in: selection, with: (leading ? " " : "") + insertion + (trailing ? " " : ""))
        return NSRange(location: selection.location + (leading ? 1 : 0), length: (insertion as NSString).length)
    }

    private static func isSpace(_ character: String) -> Bool {
        character.unicodeScalars.allSatisfy(CharacterSet.whitespacesAndNewlines.contains)
    }

    private static func closesPhrase(_ character: String) -> Bool {
        ".,;:!?)]}”’".contains(character)
    }

    /// Adds an annotation, replacing any it overlaps: the cook's latest
    /// choice wins.
    private mutating func add(_ annotation: InstructionAnnotation) {
        annotations.removeAll { $0.overlaps(annotation) }
        annotations.append(annotation)
        annotations.sort { $0.range.location < $1.range.location }
    }
}
