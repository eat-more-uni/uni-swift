import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct InternalPrototypeFeed: View {
    static var isEnabled: Bool {
        Bundle.main.object(forInfoDictionaryKey: "UNI_INTERNAL_PROTOTYPE") as? String == "YES"
    }

    private enum Sheet: String, Identifiable {
        case photo, recipe
        var id: String { rawValue }
    }

    @State private var session = InternalPrototypeSession<UIImage>()
    @State private var sheet: Sheet?

    var body: some View {
        UniScreen("Feed", swipesBetweenTabs: true) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: UniSpace.s5) {
                    actions
                    if session.posts.isEmpty {
                        ContentUnavailableView("No meal photos yet", systemImage: "photo", description: Text("Add a test photo of something you cooked."))
                    }
                    ForEach(session.posts) { post in
                        VStack(alignment: .leading, spacing: UniSpace.s2) {
                            Image(uiImage: post.photo)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: .infinity, maxHeight: 380)
                                .background(UniColor.surfaceWarm)
                                .clipShape(.rect(cornerRadius: UniRadius.md))
                                .accessibilityLabel("Meal photo")
                            if !post.caption.isEmpty {
                                Text(post.caption).uniText(UniFont.body)
                            }
                        }
                    }
                }
                .frame(maxWidth: 600)
                .padding(UniSpace.s4)
                .frame(maxWidth: .infinity)
            }
        }
        .sheet(item: $sheet) { destination in
            NavigationStack {
                switch destination {
                case .photo:
                    PrototypeMealComposer { photo, caption in
                        session.addPhoto(photo, caption: caption)
                    }
                case .recipe:
                    PrototypeImportEditor(saved: session.draft) { draft in
                        session.keep(draft)
                    }
                }
            }
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: UniSpace.s2) {
            Text("Private preview · Clears when you quit Uni")
                .uniText(UniFont.bodySmall)
                .foregroundStyle(UniColor.ink3)
            Button {
                sheet = .photo
            } label: {
                Label("Add meal photo", systemImage: "photo.badge.plus")
                    .frame(minHeight: 44)
            }
            .disabled(!session.canAddPhoto)
            if !session.canAddPhoto {
                Text("This preview holds six photos per session.").uniText(UniFont.bodySmall)
            }
            Button {
                sheet = .recipe
            } label: {
                Label(session.draft == nil ? "Try recipe import" : "Open import draft", systemImage: "doc.text")
                    .frame(minHeight: 44)
            }
        }
        .buttonStyle(.bordered)
    }
}

private struct PrototypeMealComposer: View {
    let add: (UIImage, String) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var item: PhotosPickerItem?
    @State private var prepared: (item: PhotosPickerItem, image: UIImage)?
    @State private var caption = ""
    @State private var errorMessage: String?

    private var currentImage: UIImage? {
        guard let item, let prepared, item == prepared.item else { return nil }
        return prepared.image
    }

    var body: some View {
        Form {
            Section {
                PhotosPicker(selection: $item, matching: .images) {
                    Label(item == nil ? "Choose photo" : "Choose another photo", systemImage: "photo")
                }
                if let image = currentImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 260)
                        .accessibilityLabel("Selected meal photo")
                } else if let errorMessage {
                    Text(errorMessage).foregroundStyle(UniColor.destructive)
                } else if item != nil {
                    ProgressView("Preparing photo")
                }
                TextField("Caption (optional)", text: $caption, axis: .vertical)
            } header: {
                Text("Meal photo")
            } footer: {
                Text("Use a test photo. Nothing is posted or uploaded by Uni.")
            }
        }
        .navigationTitle("Add meal photo")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Add") {
                    if let image = currentImage, add(image, caption) { dismiss() }
                }
                .disabled(currentImage == nil)
            }
        }
        .task(id: item) { [item] in
            guard !Task.isCancelled, item == self.item else { return }
            errorMessage = nil
            prepared = nil
            guard let item else { return }
            do {
                guard let original = try await item.loadTransferable(type: Data.self) else { throw CoverError.notImage }
                try Task.checkCancellation()
                let types = item.supportedContentTypes
                let jpeg = try await Self.preparePhoto(original, contentTypes: types)
                guard !Task.isCancelled, item == self.item else { return }
                guard let image = UIImage(data: jpeg) else { throw CoverError.encodingFailed }
                prepared = (item, image)
            } catch {
                guard !Task.isCancelled, item == self.item else { return }
                errorMessage = "Couldn’t prepare this photo. Choose a smaller image and try again."
            }
        }
    }

    @concurrent private static func preparePhoto(_ data: Data, contentTypes: [UTType]) async throws -> Data {
        try Task.checkCancellation()
        return try CoverUpload.prepare(data: data, contentTypes: contentTypes, maxPixels: 768)
    }
}

private struct PrototypeImportEditor: View {
    let keep: (InternalPrototypeDraft) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var draft: InternalPrototypeDraft
    @State private var editing: Bool

    init(saved: InternalPrototypeDraft?, keep: @escaping (InternalPrototypeDraft) -> Bool) {
        self.keep = keep
        _draft = State(initialValue: saved ?? InternalPrototypeDraft())
        _editing = State(initialValue: saved != nil)
    }

    var body: some View {
        Form {
            if editing {
                Section {
                    TextField("Title", text: $draft.title)
                    TextField("Ingredients", text: $draft.ingredients, axis: .vertical)
                    TextField("Instructions", text: $draft.instructions, axis: .vertical)
                } header: {
                    Text("Editable recipe")
                } footer: {
                    Text("Keeping this draft replaces the previous preview draft. It won’t save to your library or publish anything.")
                }
                Button("Try other recipe text") { editing = false }
            } else {
                Section {
                    TextEditor(text: $text)
                        .frame(minHeight: 142)
                        .accessibilityLabel("Recipe text")
                    Button("Use sample recipe") { text = InternalPrototypeDraft.sampleText }
                    Button("Preview recipe") {
                        draft = InternalPrototypeDraft.parse(text)
                        editing = true
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } header: {
                    Text("Recipe text")
                } footer: {
                    Text("Paste the title, then use Ingredients and Instructions headings. Links, video and audio aren’t read by this preview.")
                }
            }
        }
        .navigationTitle("Import preview")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            if editing {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Keep draft") {
                        if keep(draft) { dismiss() }
                    }
                    .disabled(!draft.hasContent)
                }
            }
        }
    }
}
