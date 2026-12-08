import SwiftUI

struct FolderCreationPanel: View {
    @Binding var name: String
    let errorMessage: String?
    let isCreating: Bool
    var isNameEditable: Bool = true
    var message: String? = "Name this folder."
    var actionTitle: String = "Create"
    var creatingTitle: String = "Creating…"
    let create: () -> Void
    let cancel: () -> Void

    @FocusState private var isNameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: UniSpace.s3) {
            if let message {
                Text(message)
                    .uniText(UniFont.bodySmall)
                    .foregroundStyle(UniColor.ink3)
            }

            TextField("Folder name", text: $name)
                .textInputAutocapitalization(.words)
                .submitLabel(.done)
                .focused($isNameFocused)
                .onSubmit(submit)
                .padding(UniSpace.s4)
                .background(UniColor.surfaceWarm, in: RoundedRectangle(cornerRadius: UniRadius.md))
                .overlay {
                    RoundedRectangle(cornerRadius: UniRadius.md)
                        .strokeBorder(
                            errorMessage == nil ? UniColor.hairlineStrong : UniColor.destructive,
                            lineWidth: 1
                        )
                }
                .disabled(isCreating || !isNameEditable)
                .accessibilityIdentifier("folder-name-input")

            if let errorMessage {
                Text(errorMessage)
                    .uniText(UniFont.bodySmall)
                    .foregroundStyle(UniColor.destructive)
            }

            HStack(spacing: UniSpace.s3) {
                UniWideButton(
                    "Cancel",
                    tint: UniColor.gray,
                    style: .plain,
                    cornerRadius: UniRadius.md,
                    action: cancel
                )

                UniWideButton(
                    isCreating ? creatingTitle : actionTitle,
                    tint: UniColor.selected,
                    cornerRadius: UniRadius.md,
                    action: submit
                )
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isCreating)
            }
            .disabled(isCreating)
        }
        .padding(.horizontal, UniSpace.s5)
        .padding(.top, UniSpace.s2)
        .padding(.bottom, UniSpace.s5)
        .onAppear { isNameFocused = true }
    }

    private func submit() {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !isCreating else { return }
        create()
    }
}
