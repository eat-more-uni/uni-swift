import SwiftUI
import UIKit

/// A span of text drawn as a chip: a rounded pill behind the words, with a
/// timer icon in front for timers. The words stay ordinary text, so they
/// wrap, select and edit like the rest; removing a chip never removes text.
struct UniChip: Equatable {
    enum Kind: Equatable {
        case ingredient
        case timer
    }

    let range: NSRange
    let kind: Kind
}

extension NSAttributedString.Key {
    /// Marks text drawn as a chip; the value is its `UniChip.Kind`.
    static let uniChip = NSAttributedString.Key("UniChip")
}

/// How chip text is laid out and drawn.
enum UniChipStyle {
    /// Space between a chip's edge and its rendered content.
    static let padding: CGFloat = 1.5
    /// Space between a chip and the text beside it.
    static let gap: CGFloat = 4
    static let iconSize: CGFloat = 14
    static let lineSpacing: CGFloat = 8

    /// Room kerned in before a chip's first character: the gap, the padding,
    /// and for a timer, its icon.
    static func leadingSpace(for kind: UniChip.Kind) -> CGFloat {
        gap + padding + (kind == .timer ? iconSize + 3 : 0)
    }

    /// Room kerned in after a chip's last character.
    static let trailingSpace = padding + gap

    /// `text` with each chip marked and room made around it. A chip at the
    /// very start has no character before it to kern, so the first line is
    /// indented instead.
    static func attributedText(_ text: String, chips: [UniChip], font: UIFont, color: UIColor) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let length = result.length
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        for chip in chips where chip.range.length > 0 && NSMaxRange(chip.range) <= length {
            result.addAttributes(
                [.uniChip: chip.kind, .foregroundColor: UIColor(textColor(for: chip.kind))],
                range: chip.range
            )
            if chip.range.location > 0 {
                result.addAttribute(.kern, value: leadingSpace(for: chip.kind), range: NSRange(location: chip.range.location - 1, length: 1))
            } else {
                paragraph.firstLineHeadIndent = leadingSpace(for: chip.kind) - gap
            }
            result.addAttribute(.kern, value: trailingSpace, range: NSRange(location: NSMaxRange(chip.range) - 1, length: 1))
        }
        result.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: length))
        return result
    }

    static func fillColor(for kind: UniChip.Kind) -> Color {
        kind == .timer ? UniColor.timerChip : UniColor.ingredientChip
    }

    static func textColor(for kind: UniChip.Kind) -> Color {
        kind == .timer ? UniColor.timerChipText : UniColor.ingredientChipText
    }
}

/// Draws chip backgrounds under their text. A line never breaks inside or
/// just before a chip, so each chip stays whole and keeps the room kerned
/// in front of it, unless it's wider than a line.
final class UniChipLayoutManager: NSLayoutManager, NSLayoutManagerDelegate {
    override init() {
        super.init()
        delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldBreakLineByWordBeforeCharacterAt charIndex: Int
    ) -> Bool {
        guard let storage = textStorage, charIndex > 0, charIndex < storage.length else { return true }
        return storage.attribute(.uniChip, at: charIndex, effectiveRange: nil) == nil
    }

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage, let container = textContainers.first else { return }
        let characters = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        storage.enumerateAttribute(.uniChip, in: characters) { value, range, _ in
            guard let kind = value as? UniChip.Kind else { return }
            let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            var lines: [CGRect] = []
            enumerateEnclosingRects(
                forGlyphRange: glyphs,
                withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                in: container
            ) { rect, _ in
                lines.append(rect.offsetBy(dx: origin.x, dy: origin.y))
            }
            for (index, line) in lines.enumerated() {
                self.drawChip(kind, around: line, isFirst: index == 0, isLast: index == lines.count - 1)
            }
        }
    }

    /// The chip's first line has room kerned in before it, its last line room
    /// after; where it wraps, the padding spills into the line's margins.
    private func drawChip(_ kind: UniChip.Kind, around glyphs: CGRect, isFirst: Bool, isLast: Bool) {
        let lead = isFirst ? UniChipStyle.leadingSpace(for: kind) - UniChipStyle.gap : UniChipStyle.padding
        let trail = isLast ? -UniChipStyle.gap : UniChipStyle.padding
        // The enclosing rect includes the line spacing below the text.
        let height = glyphs.height - UniChipStyle.lineSpacing + UniChipStyle.padding * 2
        let chip = CGRect(
            x: glyphs.minX - lead,
            y: glyphs.minY - UniChipStyle.padding,
            width: glyphs.width + lead + trail,
            height: height
        )
        UIColor(UniChipStyle.fillColor(for: kind)).setFill()
        UIBezierPath(roundedRect: chip, cornerRadius: chip.height / 2).fill()

        guard kind == .timer, isFirst else { return }
        let configuration = UIImage.SymbolConfiguration(pointSize: UniChipStyle.iconSize - 1, weight: .semibold)
        let icon = UIImage(systemName: "timer", withConfiguration: configuration)?
            .withTintColor(UIColor(UniChipStyle.textColor(for: kind)), renderingMode: .alwaysOriginal)
        let size = UniChipStyle.iconSize
        icon?.draw(in: CGRect(
            x: chip.minX + UniChipStyle.padding,
            y: chip.midY - size / 2,
            width: size,
            height: size
        ))
    }
}

/// A text view that draws chips, on its own TextKit 1 stack so a layout
/// manager can paint behind the text.
final class UniChipTextView: UITextView {
    private let chipStorage: NSTextStorage

    init() {
        let storage = NSTextStorage()
        let layoutManager = UniChipLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        // Room on the leading edge for a chip that starts a wrapped line.
        container.lineFragmentPadding = UniChipStyle.padding
        layoutManager.addTextContainer(container)
        chipStorage = storage
        super.init(frame: .zero, textContainer: container)
        isScrollEnabled = false
        backgroundColor = .clear
        // Count the chip's vertical overflow in intrinsic measurement so its
        // containing card cannot clip it against adjacent content.
        textContainerInset = UIEdgeInsets(
            top: UniChipStyle.padding,
            left: 0,
            bottom: UniChipStyle.padding,
            right: 0
        )
        adjustsFontForContentSizeCategory = true
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Restyles in place, keeping the selection and any marked text.
    func applyChips(_ chips: [UniChip], font: UIFont, color: UIColor) {
        let styled = UniChipStyle.attributedText(text ?? "", chips: chips, font: font, color: color)
        let selection = selectedRange
        textStorage.beginEditing()
        styled.enumerateAttributes(in: NSRange(location: 0, length: styled.length)) { attributes, range, _ in
            textStorage.setAttributes(attributes, range: range)
        }
        textStorage.endEditing()
        selectedRange = selection
        typingAttributes = [.font: font, .foregroundColor: color]
    }

    func fittingHeight(forWidth width: CGFloat) -> CGFloat {
        sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
    }
}

/// Read-only text with chips: selectable, not editable.
struct UniChipText: UIViewRepresentable {
    let text: String
    let chips: [UniChip]
    var font: UIFont = .systemFont(ofSize: UniFont.body.size)
    var color: Color = UniFont.body.color

    func makeUIView(context: Context) -> UniChipTextView {
        let view = UniChipTextView()
        view.isEditable = false
        view.isSelectable = true
        return view
    }

    func updateUIView(_ view: UniChipTextView, context: Context) {
        let content = Content(text: text, chips: chips, font: font)
        guard context.coordinator.shown != content else { return }
        context.coordinator.shown = content
        view.text = text
        view.applyChips(chips, font: font, color: UIColor(color))
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UniChipTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0 else { return nil }
        return CGSize(width: width, height: uiView.fittingHeight(forWidth: width))
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// What was last drawn, so an unchanged update doesn't restyle and
    /// invalidate layout again.
    struct Content: Equatable {
        let text: String
        let chips: [UniChip]
        let font: UIFont
    }

    final class Coordinator {
        var shown: Content?
    }
}
