import Testing
import UIKit
@testable import Uni

@MainActor
struct UniChipTextTests {
    private let font = UIFont.systemFont(ofSize: 16)

    private func styled(_ text: String, _ chips: [UniChip]) -> NSAttributedString {
        UniChipStyle.attributedText(text, chips: chips, font: font, color: .label)
    }

    private func kern(_ text: NSAttributedString, at index: Int) -> CGFloat {
        text.attribute(.kern, at: index, effectiveRange: nil) as? CGFloat ?? 0
    }

    @Test func keeps_the_text() {
        let text = styled("Mix flour.", [UniChip(range: NSRange(location: 4, length: 5), kind: .ingredient)])

        #expect(text.string == "Mix flour.")
    }

    @Test func marks_the_chip_range() {
        let text = styled("Mix flour.", [UniChip(range: NSRange(location: 4, length: 5), kind: .ingredient)])
        var range = NSRange()

        let kind = text.attribute(
            .uniChip, at: 4, longestEffectiveRange: &range, in: NSRange(location: 0, length: text.length)
        ) as? UniChip.Kind

        #expect(kind == .ingredient)
        #expect(range == NSRange(location: 4, length: 5))
        #expect(text.attribute(.uniChip, at: 3, effectiveRange: nil) == nil)
    }

    @Test func makes_room_on_both_sides_of_a_chip() {
        let text = styled("Mix flour.", [UniChip(range: NSRange(location: 4, length: 5), kind: .ingredient)])

        #expect(kern(text, at: 3) == UniChipStyle.leadingSpace(for: .ingredient))
        #expect(kern(text, at: 8) == UniChipStyle.trailingSpace)
        #expect(kern(text, at: 5) == 0)
    }

    @Test func makes_more_room_before_a_timer_for_its_icon() {
        #expect(UniChipStyle.leadingSpace(for: .timer) > UniChipStyle.leadingSpace(for: .ingredient))
    }

    @Test func chip_at_the_start_indents_the_first_line_instead() {
        let text = styled("Flour first.", [UniChip(range: NSRange(location: 0, length: 5), kind: .timer)])

        let paragraph = text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle

        #expect(paragraph?.firstLineHeadIndent == UniChipStyle.leadingSpace(for: .timer) - UniChipStyle.gap)
    }

    @Test func text_without_chips_is_not_indented() {
        let text = styled("Mix.", [])

        let paragraph = text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle

        #expect(paragraph?.firstLineHeadIndent == 0)
    }

    @Test func ignores_a_chip_past_the_end() {
        let text = styled("Mix.", [UniChip(range: NSRange(location: 2, length: 9), kind: .ingredient)])

        #expect(text.attribute(.uniChip, at: 2, effectiveRange: nil) == nil)
    }

    @Test func styles_empty_text() {
        #expect(styled("", []).length == 0)
    }
}
