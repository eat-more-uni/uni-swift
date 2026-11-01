import UIKit
import SwiftUI
import UniformTypeIdentifiers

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

        message.text = "Reading the shared link…"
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
        read(providers, at: 0, fallbackText: fallbackText)
    }

    private func read(
        _ providers: [NSItemProvider],
        at index: Int,
        fallbackText: String?
    ) {
        guard providers.indices.contains(index) else {
            finish(with: fallbackText.flatMap(SharedImportInbox.link(in:)))
            return
        }
        let provider = providers[index]
        let types = [UTType.url.identifier, UTType.plainText.identifier]
            .filter { provider.hasItemConformingToTypeIdentifier($0) }
        read(provider, types: types, at: 0) { [weak self] url in
            guard let self else { return }
            if let url {
                self.finish(with: url)
            } else {
                self.read(providers, at: index + 1, fallbackText: fallbackText)
            }
        }
    }

    private func read(
        _ provider: NSItemProvider,
        types: [String],
        at index: Int,
        completion: @escaping (URL?) -> Void
    ) {
        guard types.indices.contains(index) else {
            completion(nil)
            return
        }
        provider.loadItem(forTypeIdentifier: types[index], options: nil) { [weak self] item, _ in
            let url: URL?
            switch item {
            case let value as URL:
                url = SharedImportInbox.acceptedURL(value)
            case let value as String:
                url = SharedImportInbox.link(in: value)
            case let value as Data:
                url = String(data: value, encoding: .utf8)
                    .flatMap(SharedImportInbox.link(in:))
            default:
                url = nil
            }
            DispatchQueue.main.async {
                guard let self else { return }
                if let url {
                    completion(url)
                } else {
                    self.read(provider, types: types, at: index + 1, completion: completion)
                }
            }
        }
    }

    private func finish(with url: URL?) {
        if let url {
            if SharedImportAuth.accessToken() != nil,
               let client = try? ShareImportClient() {
                showPreview(for: url, client: client)
                return
            }
            do {
                try SharedImportInbox.enqueue(url)
                message.text = "Link saved. Open Uni to import the recipe."
            } catch SharedImportInbox.InboxError.full {
                message.text = "Open Uni to import your saved links before sharing more."
            } catch {
                message.text = "Couldn’t save this link. Try again in Uni."
            }
        } else {
            message.text = "No recipe link was shared."
        }
        doneButton.isEnabled = true
    }

    private func showPreview(for url: URL, client: ShareImportClient) {
        stack?.removeFromSuperview()
        preferredContentSize = CGSize(width: 360, height: 640)
        let preview = UIHostingController(rootView: ShareImportView(
            sourceURL: url,
            client: client,
            close: { [weak self] in self?.done() },
            openRecipe: { [weak self] recipeID, completion in
                guard let self,
                      let url = URL(string: "uni://recipe/\(recipeID.uuidString)")
                else { completion(false); return }
                guard let context = self.extensionContext else {
                    completion(false)
                    return
                }
                context.open(url) { opened in
                    DispatchQueue.main.async { completion(opened) }
                }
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
