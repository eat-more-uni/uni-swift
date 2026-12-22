import PhotosUI
import SwiftUI

struct SocialEnrollmentView: View {
    let membership: SocialMembership
    @Bindable var draft: SocialEnrollmentDraft
    let rules: SocialRules
    let close: () -> Void
    let finish: () -> Void
    @State private var photoItem: PhotosPickerItem?
    @State private var photoError: String?
    @State private var loadingPhoto = false
    @FocusState private var identityField: Field?

    private enum Field { case name, handle }

    var body: some View {
        NavigationStack {
            Form {
                switch draft.step {
                case .identity: identity
                case .photo: photo
                case .rules: agreement
                }
            }
            .scrollContentBackground(.hidden)
            .background(UniColor.canvas)
            .navigationTitle(draft.existing == nil ? "Join Uni Social" : "Review Uni Social rules")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not now", action: close)
                        .accessibilityIdentifier("social-enrollment-later")
                        .disabled(membership.isSaving)
                }
            }
        }
        .interactiveDismissDisabled(membership.isSaving)
        .task(id: photoItem) {
            guard let item = photoItem else { return }
            loadingPhoto = true
            photoError = nil
            defer { if item == photoItem { loadingPhoto = false } }
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else { throw CoverError.notImage }
                let prepared = try CoverUpload.prepare(data: data, contentTypes: item.supportedContentTypes, maxPixels: 512)
                guard !Task.isCancelled, item == photoItem else { return }
                draft.avatar = prepared
            } catch {
                guard !Task.isCancelled, item == photoItem else { return }
                photoError = "Couldn’t use that photo. Choose another or continue without it."
            }
        }
    }

    private var identity: some View {
        Group {
            Section {
                TextField("Display name", text: $draft.name)
                    .focused($identityField, equals: .name)
                    .textContentType(.nickname)
                    .submitLabel(.next)
                    .onSubmit { identityField = .handle }
                    .accessibilityIdentifier("social-display-name")
                HStack {
                    Text("@").accessibilityHidden(true)
                    TextField(draft.suggestedHandle, text: $draft.handle)
                        .focused($identityField, equals: .handle)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Handle")
                        .accessibilityIdentifier("social-handle")
                        .onChange(of: draft.handle) { draft.handleError = nil }
                }
                if let error = draft.handleError {
                    Text(error).foregroundStyle(UniColor.destructive)
                        .accessibilityIdentifier("social-handle-error")
                }
            } header: {
                Text("How cooks will see you")
            } footer: {
                Text("Use 1–60 characters for your name and 3–30 letters, numbers or underscores for your handle.")
            }
            Section {
                Button("Continue") {
                    if let identity = draft.identity {
                        draft.handle = identity.handle
                        identityField = nil
                        draft.step = .photo
                    }
                }
                .disabled(draft.identity == nil)
                .accessibilityIdentifier("social-identity-next")
            }
        }
    }

    private var photo: some View {
        Group {
            Section("Optional profile photo") {
                SocialAvatar(name: draft.name, image: draft.avatar.flatMap { UIImage(data: $0) })
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label(draft.avatar == nil ? "Choose photo" : "Change photo", systemImage: "photo")
                }
                if loadingPhoto { ProgressView("Preparing photo") }
                if let photoError { Text(photoError).foregroundStyle(UniColor.destructive) }
                if draft.avatar != nil {
                    Button("Remove photo", role: .destructive) {
                        photoItem = nil
                        loadingPhoto = false
                        photoError = nil
                        draft.avatar = nil
                    }
                }
            }
            Section {
                Button(draft.avatar == nil ? "Skip photo" : "Continue") { draft.step = .rules }
                    .disabled(loadingPhoto)
                    .accessibilityIdentifier("social-photo-next")
                Button("Back to name and handle") { draft.step = .identity }
                    .disabled(loadingPhoto)
            }
        }
    }

    private var agreement: some View {
        Group {
            Section("Before you join") {
                Text("Public means signed-in Uni cooks. Your existing Kitchen stays private.")
                if draft.existing == nil {
                    Text("New original recipes and meal posts start with Public selected. Change the defaults later in Profile → Settings. Joining doesn’t share anything.")
                }
                NavigationLink("Community Rules") {
                    SocialRulesDocument(title: "Community Rules", text: rules.communityRules)
                }
                NavigationLink("Terms of Use") {
                    SocialRulesDocument(title: "Terms of Use", text: rules.terms)
                }
            }
            Section {
                if let error = draft.error {
                    Text(error).foregroundStyle(UniColor.destructive)
                        .accessibilityIdentifier("social-enrollment-error")
                }
                if membership.isSaving {
                    ProgressView("Saving profile")
                } else {
                    Button("Agree and join") {
                        Task { if await membership.accept(rules) { finish() } }
                    }
                    .accessibilityIdentifier("social-enrollment-accept")
                    if draft.existing == nil {
                        Button("Back to photo") { draft.step = .photo }
                    }
                }
            }
        }
    }
}

private struct SocialRulesDocument: View {
    let title: String
    let text: String

    var body: some View {
        ScrollView {
            Text(text).uniText(UniFont.body)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(UniSpace.s4)
        }
        .background(UniColor.canvas)
        .navigationTitle(title)
    }
}

struct SocialAvatar: View {
    let name: String
    let image: UIImage?

    var body: some View {
        Circle()
            .fill(UniColor.tealWash)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    let initials = name.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first)
                    Text(initials.isEmpty ? "?" : String(initials).uppercased())
                        .font(UniFont.label.font)
                        .foregroundStyle(UniColor.selectedInk)
                        .padding(4)
                        .minimumScaleFactor(0.4)
                        .lineLimit(1)
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(Circle())
            .accessibilityHidden(true)
    }
}
