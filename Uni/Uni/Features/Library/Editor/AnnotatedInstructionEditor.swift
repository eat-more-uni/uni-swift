import SwiftUI
import UIKit

/// A step's text with each annotation shown as a chip in place of its words.
/// Typing moves chips along; deleting a chip deletes its words and its
/// annotation, as one undoable step.
///
/// Built on `UITextView`, whose text attachments make each chip one whole
/// character that the caret can't enter.
struct AnnotatedInstructionEditor: UIViewRepresentable {
    @Binding var instruction: RecipeEditorViewModel.EditableInstruction
    let editingBegan: () -> Void
    let editingEnded: () -> Void
    /// The selection, in the instruction's plain text.
    let selectionChanged: (NSRange) -> Void
    /// Runs an edit that deletes annotations as an undo step of its own.
    let annotationEdit: (() -> Void) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UniChipTextView {
        let textView = UniChipTextView()
        textView.delegate = context.coordinator
        textView.textFont = Self.font
        textView.accessibilityIdentifier = "recipe-instruction-\(instruction.id)"
        textView.accessibilityLabel = "Instruction"
        return textView
    }

    func updateUIView(_ textView: UniChipTextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.show(instruction, in: textView)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UniChipTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? uiView.bounds.width
        guard width > 0 else { return nil }
        return CGSize(width: width, height: max(uiView.fittingHeight(forWidth: width), Self.font.lineHeight))
    }

    private static var font: UIFont { .preferredFont(forTextStyle: .body) }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: AnnotatedInstructionEditor
        /// What the text view shows, so an update that changes nothing
        /// doesn't rebuild it and lose the input method's marked text.
        private var shown: Shown?

        private struct Shown: Equatable {
            let text: String
            let annotations: [InstructionAnnotation]
        }

        init(_ parent: AnnotatedInstructionEditor) {
            self.parent = parent
        }

        /// Rebuilds the text view when the instruction changed elsewhere, as
        /// when linking, undoing or auto annotating, keeping the caret where
        /// it was in the plain text, or after a newly inserted chip.
        func show(_ instruction: RecipeEditorViewModel.EditableInstruction, in textView: UniChipTextView) {
            let content = Shown(text: instruction.text, annotations: instruction.annotations)
            guard content != shown, textView.markedTextRange == nil else { return }
            let selection = textView.plainSelection
            let previousIDs = shown.map { Set($0.annotations.map(\.id)) }
            shown = content
            textView.show(instruction.text, spans: instruction.annotations.map { $0.span() })
            textView.plainSelection = Self.selection(selection, after: instruction, previousIDs: previousIDs)
        }

        /// A new chip where the selection was, as after linking it or
        /// inserting at the caret, puts the caret past it so typing continues
        /// the sentence. Otherwise the selection keeps its place.
        private static func selection(
            _ selection: NSRange,
            after instruction: RecipeEditorViewModel.EditableInstruction,
            previousIDs: Set<UUID>?
        ) -> NSRange {
            let length = (instruction.text as NSString).length
            if let previousIDs, let added = instruction.annotations.first(where: { annotation in
                !previousIDs.contains(annotation.id)
                    && annotation.range.location - 1 <= selection.location
                    && selection.location <= NSMaxRange(annotation.range)
            }) {
                return NSRange(location: min(length, NSMaxRange(added.range)), length: 0)
            }
            let location = min(length, selection.location)
            return NSRange(location: location, length: min(selection.length, length - location))
        }

        // MARK: Editing

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            // Typing beside a chip mustn't inherit its attachment.
            if let textView = textView as? UniChipTextView {
                textView.typingAttributes = textView.textAttributes
            }
            return true
        }

        func textViewDidChange(_ textView: UITextView) {
            guard let textView = textView as? UniChipTextView else { return }
            let displayed = textView.content
            var instruction = parent.instruction
            let deletedAnnotation = instruction.applyDisplayed(displayed.text, spans: displayed.spans)
            shown = Shown(text: instruction.text, annotations: instruction.annotations)
            if deletedAnnotation {
                parent.annotationEdit { parent.instruction = instruction }
            } else {
                parent.instruction = instruction
            }
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard let textView = textView as? UniChipTextView else { return }
            parent.selectionChanged(textView.plainSelection)
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            parent.editingBegan()
            textViewDidChangeSelection(textView)
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            parent.editingEnded()
        }
    }
}

/// Picks a fixed duration or a range for a timer annotation.
struct TimerDurationPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var duration = TimerDuration(minimumSeconds: 600, maximumSeconds: 600)

    /// The selected text the timer will cover, or nil to insert new text.
    let selectedText: String?
    let add: (TimerDuration) -> Void

    private var isValid: Bool {
        duration.minimumSeconds > 0 && duration.maximumSeconds >= duration.minimumSeconds
    }

    var body: some View {
        NavigationStack {
            Form {
                if let selectedText {
                    Section("Timer for") {
                        Text(selectedText)
                    }
                }
                Section {
                    UniDurationPicker(duration: $duration, allowsRange: true)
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
                        add(duration)
                        dismiss()
                    }
                    .disabled(!isValid)
                    .accessibilityIdentifier("timer-duration-add")
                }
            }
        }
    }
}
