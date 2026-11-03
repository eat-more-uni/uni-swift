import UIKit
import SwiftUI
import UniformTypeIdentifiers

private struct SharedInput {
    let url: URL?
    let text: String?
    let imageURL: String?
    init(url: URL?, text: String?, imageURL: String? = nil) {
        self.url = url
        self.text = text
        self.imageURL = imageURL
    }
}

final class ShareViewController: UIViewController {
    private let message = UILabel()
    private let doneButton = UIButton(type: .system)
    private var stack: UIStackView?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        preferredContentSize = CGSize(width: 320, height: 200)

        let title = UILabel()
        title.text = "Share to Uni"
        title.font = .preferredFont(forTextStyle: .title2)
        title.textAlignment = .center

        message.text = "Reading the shared recipe…"
        message.numberOfLines = 0
        message.textAlignment = .center
        message.font = .preferredFont(forTextStyle: .body)

        doneButton.setTitle("Done", for: .normal)
        doneButton.isEnabled = false
        doneButton.addTarget(self, action: #selector(done), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [title, message, doneButton])
        self.stack = stack
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])

        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let providers = items.flatMap { $0.attachments ?? [] }
        let fallbackText = items.compactMap { $0.attributedContentText?.string }.first
        readPreprocessed(providers) { [weak self] input in
            guard let self else { return }
            if let input {
                self.finish(with: input)
            } else {
                self.read(providers, at: 0, fallbackText: fallbackText, textCandidate: nil)
            }
        }
    }

    private func readPreprocessed(
        _ providers: [NSItemProvider],
        completion: @escaping (SharedInput?) -> Void
    ) {
        guard let provider = providers.first(where: {
            $0.hasItemConformingToTypeIdentifier(UTType.propertyList.identifier)
        }) else {
            completion(nil)
            return
        }
        provider.loadItem(forTypeIdentifier: UTType.propertyList.identifier, options: nil) { item, _ in
            let values = (item as? [String: Any])?[NSExtensionJavaScriptPreprocessingResultsKey] as? [String: Any]
            let url = (values?["url"] as? String).flatMap(URL.init(string:))
                .flatMap(SharedImportInbox.acceptedURL)
            let rawText = (values?["text"] as? String) ?? ""
            let text = rawText.count <= 8000 && !rawText.isEmpty ? rawText : nil
            let imageURL = values?["imageURL"] as? String
            DispatchQueue.main.async {
                completion(url.map { SharedInput(url: $0, text: text, imageURL: imageURL) })
            }
        }
    }

    private func read(
        _ providers: [NSItemProvider],
        at index: Int,
        fallbackText: String?,
        textCandidate: SharedInput?
    ) {
        guard providers.indices.contains(index) else {
            finish(with: textCandidate ?? fallbackText.flatMap(Self.input(from:)))
            return
        }
        let provider = providers[index]
        let types = [UTType.url.identifier, UTType.plainText.identifier]
            .filter { provider.hasItemConformingToTypeIdentifier($0) }
        read(provider, types: types, at: 0) { [weak self] input in
            guard let self else { return }
            if input?.url != nil {
                self.finish(with: input)
            } else {
                self.read(
                    providers, at: index + 1, fallbackText: fallbackText,
                    textCandidate: textCandidate ?? input
                )
            }
        }
    }

    private func read(
        _ provider: NSItemProvider,
        types: [String],
        at index: Int,
        completion: @escaping (SharedInput?) -> Void
    ) {
        guard types.indices.contains(index) else {
            completion(nil)
            return
        }
        provider.loadItem(forTypeIdentifier: types[index], options: nil) { [weak self] item, _ in
            let input: SharedInput?
            switch item {
            case let value as URL:
                input = SharedImportInbox.acceptedURL(value).map { SharedInput(url: $0, text: nil) }
            case let value as String:
                input = Self.input(from: value)
            case let value as Data:
                input = String(data: value, encoding: .utf8).flatMap(Self.input(from:))
            default:
                input = nil
            }
            DispatchQueue.main.async {
                guard let self else { return }
                if let input {
                    completion(input)
                } else {
                    self.read(provider, types: types, at: index + 1, completion: completion)
                }
            }
        }
    }

    private static func input(from raw: String) -> SharedInput? {
        if let url = SharedImportInbox.link(in: raw) {
            return SharedInput(url: url, text: nil)
        }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasRecipeBody = text.contains("\n") || text.count >= 120
        return hasRecipeBody && text.count <= 8000 ? SharedInput(url: nil, text: text) : nil
    }

    private func finish(with input: SharedInput?) {
        if let input {
            if SharedImportAuth.accessToken() != nil,
               let client = try? ShareImportClient() {
                showPreview(for: input, client: client)
                return
            }
            if let url = input.url {
                do {
                    try SharedImportInbox.enqueue(url)
                    message.text = "Link saved. Open Uni to import the recipe."
                } catch SharedImportInbox.InboxError.full {
                    message.text = "Open Uni to import your saved links before sharing more."
                } catch {
                    message.text = "Couldn’t save this link. Try again in Uni."
                }
            } else {
                message.text = "Open Uni and sign in to import shared text."
            }
        } else {
            message.text = "No recipe link or text was shared."
        }
        doneButton.isEnabled = true
    }

    private func showPreview(for input: SharedInput, client: ShareImportClient) {
        stack?.removeFromSuperview()
        preferredContentSize = CGSize(width: 360, height: 320)
        let preview = UIHostingController(rootView: ShareImportView(
            sourceURL: input.url,
            sharedText: input.text,
            sharedImageURL: input.imageURL,
            client: client,
            close: { [weak self] in self?.done() },
            remind: { recipeID in await ShareImportReminder.schedule(recipeID: recipeID) },
            heightChanged: { [weak self] height in
                self?.preferredContentSize = CGSize(width: 360, height: height)
            }
        ))
        addChild(preview)
        preview.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(preview.view)
        NSLayoutConstraint.activate([
            preview.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            preview.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            preview.view.topAnchor.constraint(equalTo: view.topAnchor),
            preview.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        preview.didMove(toParent: self)
    }

    @objc private func done() {
        extensionContext?.completeRequest(returningItems: [])
    }
}
