import CryptoKit
import Foundation

actor OfflineRecipeCache {
    struct Library: Codable {
        let recipes: [Recipe]
        let folders: [Folder]
    }

    private let root: URL
    private var disabledFolderIDs: Set<UUID> = []
    private var isOffloaded = false

    init(userID: UUID) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        root = support.appending(path: "OfflineRecipes/\(userID.uuidString)", directoryHint: .isDirectory)
        if let data = try? Data(contentsOf: root.appending(path: "settings.json")),
           let ids = try? JSONDecoder().decode(Set<UUID>.self, from: data) {
            disabledFolderIDs = ids
        }
    }

    func disabledFolders() -> Set<UUID> { disabledFolderIDs }

    func setCaching(_ enabled: Bool, for folderID: UUID, library: Library) {
        if enabled {
            isOffloaded = false
            disabledFolderIDs.remove(folderID)
        } else {
            disabledFolderIDs.insert(folderID)
        }
        write(disabledFolderIDs, to: root.appending(path: "settings.json"))
        save(library)
    }

    func load() -> (Library?, [Recipe]) {
        let library = read(Library.self, from: root.appending(path: "library.json"))
        let details = (library?.recipes ?? []).compactMap { recipe in
            read(Recipe.self, from: detailURL(recipe.id))
        }
        return (library, details)
    }

    func save(_ library: Library) {
        guard !isOffloaded else { return }
        let previous = read(Library.self, from: root.appending(path: "library.json"))
        let previousVersions = Dictionary(uniqueKeysWithValues:
            (previous?.recipes ?? []).map { ($0.id, $0.version) }
        )
        for recipe in library.recipes where previousVersions[recipe.id] != recipe.version {
            if let path = recipe.coverPath { removeCover(path: path) }
        }
        let eligible = library.recipes.filter(shouldCache)
        write(Library(recipes: eligible, folders: library.folders), to: root.appending(path: "library.json"))
        let validIDs = Set(eligible.map { $0.id.uuidString + ".json" })
        prune(root.appending(path: "details", directoryHint: .isDirectory), keeping: validIDs)
        let validCovers = Set(eligible.compactMap(\.coverPath).map(Self.coverName))
        prune(root.appending(path: "covers", directoryHint: .isDirectory), keeping: validCovers)
    }

    func saveDetail(_ recipe: Recipe) {
        guard !isOffloaded, shouldCache(recipe) else { return }
        write(recipe, to: detailURL(recipe.id))
    }

    func coverData(path: String) -> Data? {
        guard !isOffloaded else { return nil }
        return try? Data(contentsOf: coverURL(path))
    }

    func saveCover(_ data: Data, path: String) {
        guard !isOffloaded,
              let library = read(Library.self, from: root.appending(path: "library.json")),
              library.recipes.contains(where: { $0.coverPath == path }) else { return }
        write(data, to: coverURL(path))
    }

    func removeCover(path: String) {
        try? FileManager.default.removeItem(at: coverURL(path))
    }

    func offload() {
        isOffloaded = true
        try? FileManager.default.removeItem(at: root.appending(path: "library.json"))
        try? FileManager.default.removeItem(at: root.appending(path: "details", directoryHint: .isDirectory))
        try? FileManager.default.removeItem(at: root.appending(path: "covers", directoryHint: .isDirectory))
    }

    func erase() {
        isOffloaded = true
        try? FileManager.default.removeItem(at: root)
    }

    private func shouldCache(_ recipe: Recipe) -> Bool {
        recipe.folderIDs.isEmpty || recipe.folderIDs.contains { !disabledFolderIDs.contains($0) }
    }

    private func detailURL(_ id: UUID) -> URL {
        root.appending(path: "details/\(id.uuidString).json")
    }

    private func coverURL(_ path: String) -> URL {
        root.appending(path: "covers/\(Self.coverName(path))")
    }

    private static func coverName(_ path: String) -> String {
        SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined() + ".img"
    }

    private func read<Value: Decodable>(_ type: Value.Type, from url: URL) -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func write<Value: Encodable>(_ value: Value, to url: URL) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        write(data, to: url)
    }

    private func write(_ data: Data, to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func prune(_ directory: URL, keeping names: Set<String>) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        for file in files where !names.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
