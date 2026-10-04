import Foundation
import Testing
import UIKit
@testable import Uni

@MainActor
struct UniChipContentTests {
    private let font = UIFont.systemFont(ofSize: 16)

    private func span(_ title: String, in text: String, kind: UniChip.Kind = .ingredient) -> UniChipSpan {
        UniChipSpan(chip: UniChip(id: UUID(), kind: kind, title: title), range: (text as NSString).range(of: title))
    }

    private func chipped(_ text: String, _ spans: [UniChipSpan]) -> NSAttributedString {
        UniChipContent.attributedText(text, spans: spans, attributes: [.font: font]) { chip in
            UniChipAttachment(chip: chip, textFont: font, maxWidth: 300, traits: UITraitCollection())
        }
    }

    @Test func each_chip_replaces_its_words_with_one_character() {
        let text = "Mix flour and salt."
        let shown = chipped(text, [span("flour", in: text), span("salt", in: text)])

        #expect(shown.string == "Mix \u{FFFC} and \u{FFFC}.")
    }

    @Test func plain_text_survives_a_round_trip() {
        let text = "Mix flour, rest 5–10 minutes. 🍞 done"
        let spans = [span("flour", in: text), span("5–10 minutes", in: text, kind: .timer)]

        let plain = UniChipContent.plainText(from: chipped(text, spans))

        #expect(plain.text == text)
        #expect(plain.spans == spans)
    }

    @Test func spans_that_dont_fit_stay_plain_text() {
        let text = "Mix flour."
        let flour = span("flour", in: text)
        let overlapping = UniChipSpan(chip: UniChip(id: UUID(), kind: .timer, title: "our."), range: NSRange(location: 6, length: 4))
        let outOfBounds = UniChipSpan(chip: UniChip(id: UUID(), kind: .timer, title: "x"), range: NSRange(location: 40, length: 1))

        let plain = UniChipContent.plainText(from: chipped(text, [flour, overlapping, outOfBounds]))

        #expect(plain.text == text)
        #expect(plain.spans.map(\.chip) == [flour.chip])
    }

    @Test func deleting_a_chip_deletes_its_words_and_moves_later_chips() {
        let text = "Mix flour and salt."
        let salt = span("salt", in: text)
        let shown = NSMutableAttributedString(attributedString: chipped(text, [span("flour", in: text), salt]))

        shown.deleteCharacters(in: NSRange(location: 4, length: 1))
        let plain = UniChipContent.plainText(from: shown)

        #expect(plain.text == "Mix  and salt.")
        #expect(plain.spans.map(\.chip) == [salt.chip])
        #expect(plain.spans.first?.range == NSRange(location: 9, length: 4))
    }

    @Test func a_selection_over_a_chip_covers_all_its_words() {
        let text = "Mix flour now."
        let shown = chipped(text, [span("flour", in: text)])

        #expect(UniChipContent.plainRange(for: NSRange(location: 4, length: 1), in: shown) == NSRange(location: 4, length: 5))
        #expect(UniChipContent.plainRange(for: NSRange(location: 6, length: 0), in: shown) == NSRange(location: 10, length: 0))
    }

    @Test func a_plain_caret_inside_a_chip_lands_beside_it() {
        let text = "Mix flour now."
        let shown = chipped(text, [span("flour", in: text)])

        #expect(UniChipContent.displayRange(for: NSRange(location: 6, length: 0), in: shown) == NSRange(location: 4, length: 0))
        #expect(UniChipContent.displayRange(for: NSRange(location: 4, length: 5), in: shown) == NSRange(location: 4, length: 1))
        #expect(UniChipContent.displayRange(for: NSRange(location: 10, length: 0), in: shown) == NSRange(location: 6, length: 0))
    }

    @Test func a_long_chip_is_no_wider_than_the_line() {
        let chip = UniChip(id: UUID(), kind: .ingredient, title: String(repeating: "unsalted butter ", count: 10))

        let attachment = UniChipAttachment(chip: chip, textFont: font, maxWidth: 120, traits: UITraitCollection())

        #expect(attachment.bounds.width <= 120)
    }

    @Test func voiceover_reads_the_chip_kind_and_detail() {
        let butter = UniChip(id: UUID(), kind: .ingredient, title: "Butter", detail: "2 tablespoons")
        let rest = UniChip(id: UUID(), kind: .timer, title: "5 to 10 minutes")

        #expect(butter.accessibilityLabel == "Butter, ingredient, 2 tablespoons")
        #expect(rest.accessibilityLabel == "5 to 10 minutes, timer")
    }
}
