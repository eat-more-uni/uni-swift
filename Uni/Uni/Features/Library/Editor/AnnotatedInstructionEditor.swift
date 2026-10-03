import SwiftUI
import UIKit

/// A step's text with its annotations styled in place. While it has focus,
/// a toolbar above the keyboard links the selection to an ingredient, times
/// it, unlinks it, or runs Auto annotate.
///
/// Built on `UITextView` because it reports each edit's exact range, which
/// the annotations follow; the rules themselves live in `AnnotationRanges`.
struct AnnotatedInstructionEditor: UIViewRepresentable {
    @Binding var instruction: RecipeEditorViewModel.EditableInstruction
    let ingredients: [RecipeEditorViewModel.EditableIngredient]
    /// Asks for a duration for the selection, when it doesn't spell one out.
    let chooseDuration: (NSRange) -> Void
    let autoAnnotate: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.delegate = context.coordinator
        textView.isScrollEnabled = false
        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.adjustsFontForContentSizeCategory = true
        textView.font = Self.font
        textView.accessibilityIdentifier = "recipe-instruction-\(instruction.id)"
        textView.accessibilityLabel = "Instruction"
        textView.inputAccessoryView = context.coordinator.toolbar
        context.coordinator.textView = textView
        textView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        if textView.text != instruction.text {
            let selection = coordinator.pendingSelection ?? textView.selectedRange
            textView.text = instruction.text
            textView.selectedRange = Self.clamp(selection, to: textView.text)
        }
        coordinator.pendingSelection = nil
        coordinator.restyle(textView)
        coordinator.refreshToolbar(for: textView)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? uiView.bounds.width
        guard width > 0 else { return nil }
        let height = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return CGSize(width: width, height: max(height, Self.font.lineHeight))
    }

    private static var font: UIFont { .preferredFont(forTextStyle: .body) }

    private static func clamp(_ range: NSRange, to text: String) -> NSRange {
        let length = (text as NSString).length
        let location = min(range.location, length)
        return NSRange(location: location, length: min(range.length, length - location))
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: AnnotatedInstructionEditor
        /// Where to put the caret after an action changes the text.
        var pendingSelection: NSRange?
        private var pendingEdit: (range: NSRange, replacement: String)?
        weak var textView: UITextView?

        private lazy var ingredientItem = UIBarButtonItem(
            title: "Ingredient", image: UIImage(systemName: "carrot"), menu: nil
        )
        private lazy var timerItem = UIBarButtonItem(
            title: "Timer", image: UIImage(systemName: "timer"),
            primaryAction: UIAction { [weak self] _ in self?.addTimer() }
        )
        private lazy var unlinkItem = UIBarButtonItem(
            title: "Remove annotation", image: UIImage(systemName: "eraser"),
            primaryAction: UIAction { [weak self] _ in self?.unlink() }
        )
        private lazy var autoAnnotateItem = UIBarButtonItem(
            title: "Auto annotate", image: UIImage(systemName: "wand.and.sparkles"),
            primaryAction: UIAction { [weak self] _ in self?.parent.autoAnnotate() }
        )

        lazy var toolbar: UIToolbar = {
            let toolbar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
            ingredientItem.accessibilityLabel = "Link ingredient"
            timerItem.accessibilityLabel = "Add timer"
            unlinkItem.accessibilityLabel = "Remove annotation"
            autoAnnotateItem.accessibilityLabel = "Auto annotate"
            toolbar.items = [
                ingredientItem, timerItem, unlinkItem,
                .flexibleSpace(), autoAnnotateItem,
            ]
            toolbar.sizeToFit()
            return toolbar
        }()

        init(_ parent: AnnotatedInstructionEditor) {
            self.parent = parent
        }

        // MARK: Editing

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            pendingEdit = (range, text)
            return true
        }

        func textViewDidChange(_ textView: UITextView) {
            self.textView = textView
            var instruction = parent.instruction
            if let edit = pendingEdit,
               (instruction.text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) == textView.text {
                instruction.replaceText(in: edit.range, with: edit.replacement)
            } else {
                // Dictation and some keyboards change text without saying
                // where; compare old and new text instead.
                instruction.text = textView.text
            }
            pendingEdit = nil
            parent.instruction = instruction
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            self.textView = textView
            refreshToolbar(for: textView)
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            self.textView = textView
            refreshToolbar(for: textView)
        }

        // MARK: Styling

        /// What the text view was last styled for. Restyling invalidates its
        /// layout, which SwiftUI answers with another update, so styling the
        /// same content twice would loop.
        private var styled: (text: String, annotations: [InstructionAnnotation])?
        private var menuIngredients: [MenuIngredient]?

        func restyle(_ textView: UITextView) {
            // Restyling mid-composition would cancel the input method's
            // marked text, as when typing Chinese.
            guard textView.markedTextRange == nil else { return }
            let content = (textView.text ?? "", parent.instruction.annotations)
            if let styled, styled.text == content.0, styled.annotations == content.1 { return }
            styled = content
            let base: [NSAttributedString.Key: Any] = [
                .font: AnnotatedInstructionEditor.font,
                .foregroundColor: UIColor.label,
            ]
            let storage = textView.textStorage
            let length = storage.length
            storage.beginEditing()
            storage.setAttributes(base, range: NSRange(location: 0, length: length))
            for annotation in parent.instruction.annotations where NSMaxRange(annotation.range) <= length {
                storage.addAttributes(Self.attributes(for: annotation), range: annotation.range)
            }
            storage.endEditing()
            textView.typingAttributes = base
        }

        /// Distinct color and underline per kind, so the kinds differ by
        /// more than color alone.
        private static func attributes(for annotation: InstructionAnnotation) -> [NSAttributedString.Key: Any] {
            switch annotation {
            case .ingredient:
                [
                    .font: UIFont.preferredFont(forTextStyle: .body).withWeight(.semibold),
                    .foregroundColor: UIColor(UniColor.ingredientLink),
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                ]
            case .timer:
                [
                    .foregroundColor: UIColor(UniColor.timerLink),
                    .underlineStyle: NSUnderlineStyle([.single, .patternDot]).rawValue,
                ]
            }
        }

        // MARK: Toolbar

        func refreshToolbar(for textView: UITextView) {
            let ingredients = parent.ingredients.map(MenuIngredient.init)
            if ingredients != menuIngredients {
                menuIngredients = ingredients
                ingredientItem.menu = ingredientMenu()
            }
            unlinkItem.isEnabled = !parent.instruction.annotations(touching: textView.selectedRange).isEmpty
        }

        /// What the ingredient menu shows of each ingredient.
        private struct MenuIngredient: Equatable {
            let id: UUID
            let text: String
            let quantity: String
            let unit: String

            init(_ ingredient: RecipeEditorViewModel.EditableIngredient) {
                id = ingredient.id
                text = ingredient.text
                quantity = ingredient.quantity
                unit = ingredient.unit
            }
        }

        private func ingredientMenu() -> UIMenu {
            let named = parent.ingredients.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
            guard !named.isEmpty else {
                return UIMenu(children: [UIAction(title: "Add an ingredient first.", attributes: .disabled) { _ in }])
            }
            return UIMenu(title: "Link ingredient", children: named.map { ingredient in
                let amount = [ingredient.quantity, ingredient.unit]
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
                return UIAction(title: ingredient.text, subtitle: amount.isEmpty ? nil : amount) { [weak self] _ in
                    self?.link(ingredient)
                }
            })
        }

        private func link(_ ingredient: RecipeEditorViewModel.EditableIngredient) {
            guard let textView else { return }
            var instruction = parent.instruction
            let linked = instruction.link(
                ingredientID: ingredient.id, name: ingredient.text, selection: textView.selectedRange
            )
            pendingSelection = NSRange(location: NSMaxRange(linked), length: 0)
            parent.instruction = instruction
        }

        private func addTimer() {
            guard let textView else { return }
            let selection = textView.selectedRange
            guard let duration = parent.instruction.duration(in: selection) else {
                parent.chooseDuration(selection)
                return
            }
            var instruction = parent.instruction
            let timed = instruction.addTimer(duration, selection: selection)
            pendingSelection = NSRange(location: NSMaxRange(timed), length: 0)
            parent.instruction = instruction
        }

        private func unlink() {
            guard let textView else { return }
            var instruction = parent.instruction
            instruction.removeAnnotations(touching: textView.selectedRange)
            parent.instruction = instruction
        }
    }
}

private extension UIFont {
    /// The same Dynamic Type font at another weight.
    func withWeight(_ weight: UIFont.Weight) -> UIFont {
        let descriptor = fontDescriptor.addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: weight]])
        return UIFont(descriptor: descriptor, size: 0)
    }
}

/// Picks a fixed duration or a range for a timer annotation.
struct TimerDurationPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var minimum = DurationParts(seconds: 600)
    @State private var maximum = DurationParts(seconds: 900)
    @State private var isRange = false

    /// The selected text the timer will cover, or nil to insert new text.
    let selectedText: String?
    let add: (TimerDuration) -> Void

    private var duration: TimerDuration? {
        let low = minimum.totalSeconds
        let high = isRange ? maximum.totalSeconds : low
        guard low > 0, high >= low else { return nil }
        return TimerDuration(minimumSeconds: low, maximumSeconds: high)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let selectedText {
                    Section("Timer for") {
                        Text(selectedText)
                    }
                }
                Section(isRange ? "At least" : "Length") {
                    DurationWheels(parts: $minimum)
                }
                Section {
                    Toggle("Range", isOn: $isRange)
                    if isRange {
                        DurationWheels(parts: $maximum)
                    }
                }
            }
            .navigationTitle("Timer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let duration else { return }
                        add(duration)
                        dismiss()
                    }
                    .disabled(duration == nil)
                    .accessibilityIdentifier("timer-duration-add")
                }
            }
        }
    }
}

/// A duration split for the hour, minute and second wheels.
struct DurationParts: Equatable {
    var hours: Int
    var minutes: Int
    var seconds: Int

    init(seconds total: Int) {
        hours = total / 3600
        minutes = total % 3600 / 60
        seconds = total % 60
    }

    var totalSeconds: Int { hours * 3600 + minutes * 60 + seconds }
}

private struct DurationWheels: View {
    @Binding var parts: DurationParts

    var body: some View {
        HStack(spacing: 0) {
            wheel("hr", selection: $parts.hours, range: 0..<24)
            wheel("min", selection: $parts.minutes, range: 0..<60)
            wheel("sec", selection: $parts.seconds, range: 0..<60)
        }
        .frame(height: 140)
    }

    private func wheel(_ unit: String, selection: Binding<Int>, range: Range<Int>) -> some View {
        Picker(unit, selection: selection) {
            ForEach(range, id: \.self) { value in
                Text("\(value) \(unit)").tag(value)
            }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
        .clipped()
    }
}
