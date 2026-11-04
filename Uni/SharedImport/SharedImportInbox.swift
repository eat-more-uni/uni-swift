import Foundation

enum SharedImportInbox {
    static let groupIdentifier = "group.com.eatmoreuni.uni"
    private static let savedRecipeKey = "shared-import-saved-recipe"

    struct SavedRecipe: Codable {
        let recipeID: UUID
        let userID: UUID
    }

    struct Entry: Identifiable {
        let fileURL: URL
        let sourceURL: String

        var id: URL { fileURL }
    }

    enum InboxError: Error {
        case unavailable
        case invalidURL
        case full
    }

    nonisolated static func acceptedURL(_ url: URL) -> URL? {
        let scheme = url.scheme?.lowercased()
        let port = url.port
        guard (scheme == "https" || scheme == "http"),
              url.host != nil,
              url.user == nil,
              url.password == nil,
              url.fragment == nil,
              port == nil || port == (scheme == "https" ? 443 : 80),
              url.absoluteString.utf8.count <= 2_048
        else { return nil }
        return url
    }

    static func link(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(
            types: NSTextCheckingResult.CheckingType.link.rawValue
        ) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return detector.matches(in: text, range: range)
            .compactMap(\.url)
            .compactMap(acceptedURL)
            .first
    }

    static func enqueue(_ url: URL) throws {
        guard let url = acceptedURL(url) else { throw InboxError.invalidURL }
        guard let directory = directoryURL else { throw InboxError.unavailable }
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true
        )
        guard pendingFiles(in: directory).count < 20 else { throw InboxError.full }

        let timestamp = Int(Date().timeIntervalSince1970 * 1_000)
        let name = "\(timestamp)-\(UUID().uuidString).url"
        try Data(url.absoluteString.utf8).write(
            to: directory.appendingPathComponent(name), options: .atomic
        )
    }

    static func next() -> Entry? {
        guard let directory = directoryURL else { return nil }
        for fileURL in pendingFiles(in: directory) {
            if let data = try? Data(contentsOf: fileURL),
               let value = String(data: data, encoding: .utf8),
               let url = URL(string: value),
               acceptedURL(url) != nil {
                return Entry(fileURL: fileURL, sourceURL: url.absoluteString)
            }
            try? FileManager.default.removeItem(at: fileURL)
        }
        return nil
    }

    static func remove(_ entry: Entry) {
        try? FileManager.default.removeItem(at: entry.fileURL)
    }

    static func markSaved(recipeID: UUID, userID: UUID) {
        let saved = SavedRecipe(recipeID: recipeID, userID: userID)
        guard let data = try? JSONEncoder().encode(saved) else { return }
        UserDefaults(suiteName: groupIdentifier)?.set(data, forKey: savedRecipeKey)
    }

    static func savedRecipe() -> SavedRecipe? {
        let defaults = UserDefaults(suiteName: groupIdentifier)
        guard let data = defaults?.data(forKey: savedRecipeKey) else { return nil }
        return try? JSONDecoder().decode(SavedRecipe.self, from: data)
    }

    static func clearSavedRecipe() {
        UserDefaults(suiteName: groupIdentifier)?.removeObject(forKey: savedRecipeKey)
    }

    private static var directoryURL: URL? {
        FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: groupIdentifier
        )?.appendingPathComponent("shared-imports", isDirectory: true)
    }

    private static func pendingFiles(in directory: URL) -> [URL] {
        let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil
        )
        return (files ?? [])
            .filter { $0.pathExtension == "url" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}
