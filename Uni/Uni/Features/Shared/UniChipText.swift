import SwiftUI
import UIKit

/// A span of text shown as a chip: one attachment character drawn as a
/// rounded pill with the span's words inside, and a timer icon in front for
/// timers. A chip is whole: the caret can't enter it, and deleting it
/// deletes its words.
nonisolated struct UniChip: Equatable, Identifiable {
    enum Kind: Equatable {
        case ingredient
        case timer
    }

    let id: UUID
    let kind: Kind
    /// The words the chip stands for, exactly as they read in the text.
    let title: String
    /// What VoiceOver adds after the title and kind, like an amount.
    var detail: String?

    var accessibilityLabel: String {
        let kind = kind == .timer ? "timer" : "ingredient"
        return [title, kind, detail].compactMap { $0 }.joined(separator: ", ")
    }
}

/// A chip and the span of plain text it stands for, in UTF-16 code units.
nonisolated struct UniChipSpan: Equatable {
    let chip: UniChip
    let range: NSRange
}

extension InstructionAnnotation {
    /// The chip that stands in for the annotation's text. `detail` is what
    /// VoiceOver reads after it, like the ingredient's amount.
    nonisolated func span(detail: String? = nil) -> UniChipSpan {
        let kind: UniChip.Kind = switch self {
        case .ingredient: .ingredient
        case .timer: .timer
        }
        return UniChipSpan(chip: UniChip(id: id, kind: kind, title: surfaceText, detail: detail), range: range)
    }
}

/// How chips are sized and drawn.
enum UniChipStyle {
    static let horizontalPadding: CGFloat = 6
    static let verticalPadding: CGFloat = 2
    /// Clear space either side of the pill, so a chip never touches the
    /// words beside it.
    static let margin: CGFloat = 2
    static let iconGap: CGFloat = 3
    static let lineSpacing: CGFloat = 8
    /// The chip's words are a little smaller than the text around them.
    static let fontScale: CGFloat = 0.875

    static func font(for textFont: UIFont) -> UIFont {
        .systemFont(ofSize: (textFont.pointSize * fontScale).rounded(), weight: .semibold)
    }

    static func fillColor(for kind: UniChip.Kind) -> Color {
        kind == .timer ? UniColor.timerChip : UniColor.ingredientChip
    }

    static func textColor(for kind: UniChip.Kind) -> Color {
        kind == .timer ? UniColor.timerChipText : UniColor.ingredientChipText
    }
}

/// The attachment character a chip occupies.
final class UniChipAttachment: NSTextAttachment {
    let chip: UniChip

    init(chip: UniChip, textFont: UIFont, maxWidth: CGFloat, traits: UITraitCollection) {
        self.chip = chip
        super.init(data: nil, ofType: nil)
        render(textFont: textFont, maxWidth: maxWidth, traits: traits)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Draws the pill no wider than `maxWidth`, truncating its words, and
    /// centers it on the text's capital letters.
    func render(textFont: UIFont, maxWidth: CGFloat, traits: UITraitCollection) {
        let font = UniChipStyle.font(for: textFont)
        let ink = UIColor(UniChipStyle.textColor(for: chip.kind)).resolvedColor(with: traits)
        let fill = UIColor(UniChipStyle.fillColor(for: chip.kind)).resolvedColor(with: traits)
        let icon = chip.kind == .timer
            ? UIImage(systemName: "timer", withConfiguration: UIImage.SymbolConfiguration(font: font))?
                .withTintColor(ink, renderingMode: .alwaysOriginal)
            : nil
        let iconWidth = icon.map { $0.size.width + UniChipStyle.iconGap } ?? 0
        let chrome = UniChipStyle.margin * 2 + UniChipStyle.horizontalPadding * 2 + iconWidth
        let titleAttributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
        let fullTitleWidth = (chip.title as NSString).size(withAttributes: titleAttributes).width.rounded(.up)
        let titleWidth = max(0, min(fullTitleWidth, maxWidth - chrome))
        let pillHeight = (font.lineHeight + UniChipStyle.verticalPadding * 2).rounded(.up)
        let size = CGSize(width: titleWidth + chrome, height: pillHeight)

        let format = UIGraphicsImageRendererFormat(for: traits)
        image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let pill = CGRect(x: UniChipStyle.margin, y: 0, width: size.width - UniChipStyle.margin * 2, height: pillHeight)
            fill.setFill()
            UIBezierPath(roundedRect: pill, cornerRadius: pillHeight / 2).fill()

            var x = pill.minX + UniChipStyle.horizontalPadding
            if let icon {
                icon.draw(at: CGPoint(x: x, y: pill.midY - icon.size.height / 2))
                x += iconWidth
            }
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingTail
            var attributes = titleAttributes
            attributes[.paragraphStyle] = paragraph
            (chip.title as NSString).draw(
                with: CGRect(x: x, y: pill.midY - font.lineHeight / 2, width: titleWidth, height: font.lineHeight),
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                attributes: attributes,
                context: nil
            )
        }
        image?.accessibilityLabel = chip.accessibilityLabel
        bounds = CGRect(
            x: 0,
            y: ((textFont.capHeight - pillHeight) / 2).rounded(),
            width: size.width,
            height: pillHeight
        )
    }
}

/// Turns plain text with chip spans into text whose spans are chips, and
/// back. Chips stand in for their words, so the plain text survives a round
/// trip unchanged.
enum UniChipContent {
    /// `text` with each valid span replaced by its chip. Spans out of bounds,
    /// empty, or overlapping an earlier one stay plain text.
    static func attributedText(
        _ text: String,
        spans: [UniChipSpan],
        attributes: [NSAttributedString.Key: Any],
        attachment: (UniChip) -> NSTextAttachment
    ) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text, attributes: attributes)
        var accepted: [UniChipSpan] = []
        var end = 0
        for span in spans.sorted(by: { $0.range.location < $1.range.location }) {
            guard span.range.length > 0, span.range.location >= end, NSMaxRange(span.range) <= result.length else { continue }
            accepted.append(span)
            end = NSMaxRange(span.range)
        }
        for span in accepted.reversed() {
            var chipAttributes = attributes
            chipAttributes[.attachment] = attachment(span.chip)
            result.replaceCharacters(
                in: span.range,
                with: NSAttributedString(string: attachmentCharacter, attributes: chipAttributes)
            )
        }
        return result
    }

    /// The plain text `attributed` stands for, with where each chip's words
    /// fall in it.
    static func plainText(from attributed: NSAttributedString) -> (text: String, spans: [UniChipSpan]) {
        var text = ""
        var spans: [UniChipSpan] = []
        var location = 0
        forEachPiece(of: attributed) { piece in
            switch piece {
            case let .text(string):
                text += string
                location += (string as NSString).length
            case let .chip(chip):
                let length = (chip.title as NSString).length
                spans.append(UniChipSpan(chip: chip, range: NSRange(location: location, length: length)))
                text += chip.title
                location += length
            }
        }
        return (text, spans)
    }

    /// Where `range` of `attributed` falls in its plain text. A range that
    /// covers part of a chip covers all of its words.
    static func plainRange(for range: NSRange, in attributed: NSAttributedString) -> NSRange {
        let start = plainOffset(for: range.location, in: attributed)
        let end = plainOffset(for: NSMaxRange(range), in: attributed)
        return NSRange(location: start, length: end - start)
    }

    /// Where `range` of plain text falls in `attributed`. An end inside a
    /// chip's words moves past the chip; a start inside moves before it.
    static func displayRange(for range: NSRange, in attributed: NSAttributedString) -> NSRange {
        let start = displayOffset(for: range.location, in: attributed, roundingUp: false)
        guard range.length > 0 else { return NSRange(location: start, length: 0) }
        let end = displayOffset(for: NSMaxRange(range), in: attributed, roundingUp: true)
        return NSRange(location: start, length: max(0, end - start))
    }

    static let attachmentCharacter = "\u{FFFC}"

    private enum Piece {
        case text(String)
        case chip(UniChip)
    }

    /// Plain runs and chips in order. An attachment character that isn't a
    /// chip reads as nothing.
    private static func forEachPiece(of attributed: NSAttributedString, _ body: (Piece) -> Void) {
        let string = attributed.string as NSString
        attributed.enumerateAttribute(.attachment, in: NSRange(location: 0, length: attributed.length)) { value, range, _ in
            guard let chipAttachment = value as? UniChipAttachment else {
                body(.text(string.substring(with: range).replacingOccurrences(of: attachmentCharacter, with: "")))
                return
            }
            // One attribute run can hold the chip and typed text after it.
            for offset in 0..<range.length {
                let character = string.substring(with: NSRange(location: range.location + offset, length: 1))
                body(character == attachmentCharacter ? .chip(chipAttachment.chip) : .text(character))
            }
        }
    }

    private static func plainOffset(for displayOffset: Int, in attributed: NSAttributedString) -> Int {
        var display = 0
        var plain = 0
        forEachPiece(of: attributed) { piece in
            guard display < displayOffset else { return }
            switch piece {
            case let .text(string):
                let length = (string as NSString).length
                let taken = min(length, displayOffset - display)
                display += taken
                plain += taken
            case let .chip(chip):
                display += 1
                plain += (chip.title as NSString).length
            }
        }
        return plain
    }

    private static func displayOffset(for plainOffset: Int, in attributed: NSAttributedString, roundingUp: Bool) -> Int {
        var display = 0
        var plain = 0
        forEachPiece(of: attributed) { piece in
            guard plain < plainOffset else { return }
            switch piece {
            case let .text(string):
                let length = (string as NSString).length
                let taken = min(length, plainOffset - plain)
                display += taken
                plain += taken
            case let .chip(chip):
                let length = (chip.title as NSString).length
                if plain + length <= plainOffset || roundingUp {
                    display += 1
                }
                plain += length
            }
        }
        return display
    }
}

/// A text view whose chips are attachments, editable or read-only.
final class UniChipTextView: UITextView {
    var textFont: UIFont = .preferredFont(forTextStyle: .body) {
        didSet { typingAttributes = textAttributes }
    }
    var plainTextColor: UIColor = .label {
        didSet { typingAttributes = textAttributes }
    }
    /// Called with a tapped chip and its frame in global coordinates while
    /// the view isn't editable.
    var chipTapped: ((UniChip, CGRect) -> Void)?

    private var renderedWidth: CGFloat = 0
    private lazy var tapDelegate = ChipTapDelegate(view: self)

    init() {
        super.init(frame: .zero, textContainer: nil)
        isScrollEnabled = false
        backgroundColor = .clear
        textContainerInset = .zero
        textContainer.lineFragmentPadding = 0
        adjustsFontForContentSizeCategory = true
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        typingAttributes = textAttributes

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        tap.delegate = tapDelegate
        addGestureRecognizer(tap)

        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitPreferredContentSizeCategory.self]) {
            (view: UniChipTextView, _) in view.rerenderChips()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    var textAttributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = UniChipStyle.lineSpacing
        return [.font: textFont, .foregroundColor: plainTextColor, .paragraphStyle: paragraph]
    }

    /// The plain text shown and where its chips fall.
    var content: (text: String, spans: [UniChipSpan]) {
        UniChipContent.plainText(from: attributedText ?? NSAttributedString())
    }

    /// The selection in plain-text coordinates.
    var plainSelection: NSRange {
        get { UniChipContent.plainRange(for: selectedRange, in: attributedText ?? NSAttributedString()) }
        set { selectedRange = UniChipContent.displayRange(for: newValue, in: attributedText ?? NSAttributedString()) }
    }

    func show(_ text: String, spans: [UniChipSpan]) {
        let maxWidth = chipMaxWidth
        let traits = traitCollection
        let font = textFont
        attributedText = UniChipContent.attributedText(text, spans: spans, attributes: textAttributes) { chip in
            UniChipAttachment(chip: chip, textFont: font, maxWidth: maxWidth, traits: traits)
        }
        renderedWidth = bounds.width
        typingAttributes = textAttributes
        refreshAccessibility()
    }

    func fittingHeight(forWidth width: CGFloat) -> CGFloat {
        if abs(width - renderedWidth) > 0.5 {
            renderedWidth = width
            rerenderChips(maxWidth: width)
        }
        return sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width > 0, abs(bounds.width - renderedWidth) > 0.5 {
            renderedWidth = bounds.width
            rerenderChips()
        }
    }

    private var chipMaxWidth: CGFloat {
        bounds.width > 0 ? bounds.width : 240
    }

    /// Redraws every chip for the current width, appearance and text size,
    /// keeping the selection.
    private func rerenderChips(maxWidth: CGFloat? = nil) {
        let storage = textStorage
        guard storage.length > 0 else { return }
        let maxWidth = maxWidth ?? chipMaxWidth
        let selection = selectedRange
        storage.beginEditing()
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let old = value as? UniChipAttachment else { return }
            // The text view rescales its own fonts for the text size setting.
            let font = storage.attribute(.font, at: range.location, effectiveRange: nil) as? UIFont ?? textFont
            let attachment = UniChipAttachment(chip: old.chip, textFont: font, maxWidth: maxWidth, traits: traitCollection)
            storage.addAttribute(.attachment, value: attachment, range: range)
        }
        storage.endEditing()
        selectedRange = selection
    }

    // MARK: Copying

    /// Copies the selection's words, chips included, as plain text.
    override func copy(_ sender: Any?) {
        guard let attributedText, selectedRange.length > 0 else { return }
        UIPasteboard.general.string = UniChipContent.plainText(
            from: attributedText.attributedSubstring(from: selectedRange)
        ).text
    }

    override func cut(_ sender: Any?) {
        copy(sender)
        guard let range = selectedTextRange else { return }
        replace(range, withText: "")
    }

    // MARK: Tapping

    fileprivate func chip(at point: CGPoint) -> UniChip? {
        let storage = textStorage
        guard storage.length > 0, let position = closestPosition(to: point) else { return nil }
        let offset = self.offset(from: beginningOfDocument, to: position)
        for candidate in [offset, offset - 1] where (0..<storage.length).contains(candidate) {
            guard let attachment = storage.attribute(.attachment, at: candidate, effectiveRange: nil) as? UniChipAttachment,
                  let frame = frameOfCharacter(at: candidate),
                  frame.insetBy(dx: -4, dy: -4).contains(point)
            else { continue }
            return attachment.chip
        }
        return nil
    }

    /// Where a chip sits on screen, in window coordinates, which SwiftUI
    /// calls global.
    private func screenFrame(of chip: UniChip) -> CGRect {
        var frame = CGRect.null
        textStorage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: textStorage.length)) { value, range, stop in
            guard (value as? UniChipAttachment)?.chip.id == chip.id, let characterFrame = frameOfCharacter(at: range.location) else { return }
            frame = characterFrame
            stop.pointee = true
        }
        return frame.isNull ? convert(bounds, to: nil) : convert(frame, to: nil)
    }

    private func frameOfCharacter(at offset: Int) -> CGRect? {
        guard let start = position(from: beginningOfDocument, offset: offset),
              let end = position(from: start, offset: 1),
              let range = textRange(from: start, to: end)
        else { return nil }
        return firstRect(for: range)
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard let chip = chip(at: recognizer.location(in: self)) else { return }
        chipTapped?(chip, screenFrame(of: chip))
    }

    // MARK: Accessibility

    /// Read-only chip text reads as its plain words, with each chip offered
    /// as an action.
    private func refreshAccessibility() {
        guard !isEditable else { return }
        let content = content
        accessibilityLabel = content.text
        accessibilityCustomActions = chipTapped == nil ? nil : content.spans.map { span in
            UIAccessibilityCustomAction(name: span.chip.accessibilityLabel) { [weak self] _ in
                guard let self else { return false }
                chipTapped?(span.chip, screenFrame(of: span.chip))
                return true
            }
        }
    }
}

/// Lets the chip tap begin only on a chip of read-only text, so taps and
/// presses elsewhere keep selecting text.
private final class ChipTapDelegate: NSObject, UIGestureRecognizerDelegate {
    weak var view: UniChipTextView?

    init(view: UniChipTextView) {
        self.view = view
    }

    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let view, !view.isEditable, view.chipTapped != nil else { return false }
        return view.chip(at: recognizer.location(in: view)) != nil
    }

    func gestureRecognizer(
        _ recognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

/// Read-only text with chips. Tapping a chip calls `chipTapped` with the
/// chip and its frame in global coordinates.
struct UniChipText: UIViewRepresentable {
    let text: String
    let spans: [UniChipSpan]
    var font: UIFont = .systemFont(ofSize: UniFont.body.size)
    var color: Color = UniFont.body.color
    var chipTapped: ((UniChip, CGRect) -> Void)?

    func makeUIView(context: Context) -> UniChipTextView {
        let view = UniChipTextView()
        view.isEditable = false
        view.isSelectable = true
        return view
    }

    func updateUIView(_ view: UniChipTextView, context: Context) {
        view.chipTapped = chipTapped
        let content = Content(text: text, spans: spans, font: font)
        guard context.coordinator.shown != content else { return }
        context.coordinator.shown = content
        view.textFont = font
        view.plainTextColor = UIColor(color)
        view.show(text, spans: spans)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UniChipTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0 else { return nil }
        return CGSize(width: width, height: uiView.fittingHeight(forWidth: width))
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// What was last shown, so an unchanged update doesn't rebuild the text.
    struct Content: Equatable {
        let text: String
        let spans: [UniChipSpan]
        let font: UIFont
    }

    final class Coordinator {
        var shown: Content?
    }
}
