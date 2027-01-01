import AVFoundation
import Foundation
import UniformTypeIdentifiers

struct SharedImportRecipe: Decodable {
    struct Ingredient: Decodable {
        let text: String
        let quantity: String?
        let unit: String?

        var displayText: String {
            [quantity, unit, text].compactMap { $0 }.joined(separator: " ")
        }
    }

    let sourceURL: String
    let sourceName: String?
    let title: String?
    let ingredients: [Ingredient]
    let instructions: [String]
    let imageURL: String?
    let notes: String?
    let warnings: [String]
    var localThumbnail: Data? = nil
    var localFrame: Data? = nil

    private enum CodingKeys: String, CodingKey {
        case sourceURL = "source_url"
        case sourceName = "source_name"
        case title, ingredients, instructions
        case imageURL = "image_url"
        case notes
        case warnings
    }

    var savesAsDraft: Bool {
        guard let host = URL(string: sourceURL)?.host?.lowercased() else { return false }
        return ["instagram.com", "tiktok.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    }

    var canSave: Bool {
        savesAsDraft ? !ingredients.isEmpty || !instructions.isEmpty : canPublish
    }

    private var canPublish: Bool {
        title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            && !ingredients.isEmpty && !instructions.isEmpty
    }

    var displayTitle: String {
        guard let title = title?.trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty else { return "Untitled recipe" }
        return title
    }

    #if DEBUG
    static func demo(from url: URL?) -> SharedImportRecipe {
        SharedImportRecipe(
            sourceURL: url?.absoluteString ?? "",
            sourceName: nil,
            title: "Demo: Vietnamese Chicken Salad",
            ingredients: [
                Ingredient(text: "cooked chicken, shredded", quantity: "350", unit: "g"),
                Ingredient(text: "Napa cabbage, finely shredded", quantity: "6", unit: "cups"),
                Ingredient(text: "red onion, sliced", quantity: "1/2", unit: nil),
                Ingredient(text: "fish sauce", quantity: "1/4", unit: "cup"),
            ],
            instructions: [
                "Toss the chicken and vegetables with half the dressing.",
                "Add more dressing to taste and serve with roasted peanuts.",
            ],
            imageURL: nil,
            notes: nil,
            warnings: ["demo_import"]
        )
    }
    #endif
}

struct SharedFolder: Decodable, Identifiable {
    let id: UUID
    let name: String
}

struct SharedSaveResult {
    let recipeID: UUID
    let userID: UUID
    let warnings: [String]
}

private struct SharedTextRequest: Encodable {
    let text: String
    let sourceURL: String?
    let imageURL: String?

    private enum CodingKeys: String, CodingKey {
        case text
        case sourceURL = "source_url"
        case imageURL = "image_url"
    }
}

private struct SharedLinkRequest: Encodable {
    let url: String
    let sharedText: String?
    let sharedImageURL: String?

    private enum CodingKeys: String, CodingKey {
        case url
        case sharedText = "shared_text"
        case sharedImageURL = "shared_image_url"
    }
}

private struct SharedReelRequest: Encodable {
    let sourceURL: String
    let caption: String
    let audioBase64: String?
    let audioSeconds: Double?
    let framesBase64: [String]
    let imageURL: String?

    private enum CodingKeys: String, CodingKey {
        case imageURL = "image_url"
        case sourceURL = "source_url"
        case caption
        case audioBase64 = "audio_base64"
        case audioSeconds = "audio_seconds"
        case framesBase64 = "frames_base64"
    }
}

nonisolated enum ShareImportError: LocalizedError, Equatable {
    case configuration
    case signInRequired
    case server(String, code: String? = nil)

    var errorDescription: String? {
        switch self {
        case .configuration: "Uni is not configured for sharing."
        case .signInRequired: "Open Uni and sign in, then share this link again."
        case .server(let message, _): message
        }
    }
}

struct ShareImportClient {
    private let session: URLSession
    private let apiURL: URL
    private let supabaseURL: URL
    private let publishableKey: String
    private let accessToken: () -> String?
    private let reelFetcher: ReelFetcher

    init(session: URLSession = .shared) throws {
        func setting(_ key: String) -> String? {
            guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
                  !value.isEmpty, !value.hasPrefix("$(") else { return nil }
            return value
        }
        guard let api = setting("API_BASE_URL").flatMap(URL.init(string:)),
              let supabase = setting("SUPABASE_URL").flatMap(URL.init(string:)),
              let key = setting("SUPABASE_PUBLISHABLE_KEY")
        else { throw ShareImportError.configuration }
        self.init(
            session: session,
            apiURL: api,
            supabaseURL: supabase,
            publishableKey: key,
            accessToken: { SharedImportAuth.accessToken() },
            reelFetcher: ReelFetcher()
        )
    }

    init(
        session: URLSession,
        apiURL: URL,
        supabaseURL: URL,
        publishableKey: String,
        accessToken: @escaping () -> String?,
        reelFetcher: ReelFetcher
    ) {
        self.session = session
        self.apiURL = apiURL
        self.supabaseURL = supabaseURL
        self.publishableKey = publishableKey
        self.accessToken = accessToken
        self.reelFetcher = reelFetcher
    }

    func importRecipe(
        from url: URL?, text: String?, imageURL: String?
    ) async throws -> SharedImportRecipe {
        #if DEBUG
        if Bundle.main.object(forInfoDictionaryKey: "SHARE_IMPORT_DEMO") as? String == "YES" {
            return .demo(from: url)
        }
        #endif
        let sharedText = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url {
            let request = try apiRequest(
                path: "v1/import",
                body: SharedLinkRequest(
                    url: url.absoluteString,
                    sharedText: sharedText?.isEmpty == false ? sharedText : nil,
                    sharedImageURL: imageURL
                )
            )
            guard Self.isReelLink(url) else { return try await decodeRecipe(from: request) }
            do {
                return try await decodeRecipe(from: request)
            } catch let captionFailure where Self.allowsReelFallback(after: captionFailure) {
                do {
                    return try await importReel(link: url)
                } catch ShareImportError.signInRequired {
                    throw ShareImportError.signInRequired
                } catch {
                    throw captionFailure
                }
            }
        }
        guard let sharedText, !sharedText.isEmpty else {
            throw ShareImportError.server("No recipe link or text was shared.")
        }
        return try await importSharedText(sharedText, url: nil, imageURL: imageURL)
    }

    private static func allowsReelFallback(after failure: Error) -> Bool {
        switch failure {
        case ShareImportError.server(_, code: let code?):
            return ["no_recipe_found", "post_unavailable", "extraction_failed", "social_unavailable"].contains(code)
        case let transport as URLError:
            return transport.code != .cancelled
        default:
            return false
        }
    }

    static func isReelLink(_ url: URL) -> Bool {
        ReelLocalCover.isReelLink(url)
    }

    private func importReel(link: URL) async throws -> SharedImportRecipe {
        var thumbnail: Data?
        var firstFrame: Data?
        let body = try await reelFetcher.fetch(link: link) { result in
            thumbnail = result.thumbnail
            var audio: Data?
            var seconds: Double?
            var frames: [Data] = []
            if let media = try? result.media.get() {
                audio = try? Data(contentsOf: media.audioURL)
                let duration = try? await AVURLAsset(url: media.audioURL).load(.duration)
                seconds = duration.map(CMTimeGetSeconds)
                frames = media.frameURLs.compactMap { try? Data(contentsOf: $0) }
            }
            firstFrame = frames.first
            return SharedReelRequest(
                sourceURL: link.absoluteString,
                caption: result.caption,
                audioBase64: audio?.base64EncodedString(),
                audioSeconds: seconds,
                framesBase64: frames.map { $0.base64EncodedString() },
                imageURL: result.thumbnailURL?.absoluteString
            )
        }
        var request = try apiRequest(path: "v1/import/reel", body: body)
        request.timeoutInterval = 120
        var recipe = try await decodeRecipe(from: request)
        recipe.localThumbnail = thumbnail
        recipe.localFrame = firstFrame
        return recipe
    }

    private func importSharedText(_ text: String, url: URL?, imageURL: String?) async throws -> SharedImportRecipe {
        let request = try apiRequest(
            path: "v1/import/text",
            body: SharedTextRequest(text: text, sourceURL: url?.absoluteString, imageURL: imageURL)
        )
        return try await decodeRecipe(from: request)
    }

    private func decodeRecipe(from request: URLRequest) async throws -> SharedImportRecipe {
        try JSONDecoder().decode(SharedImportRecipe.self, from: await send(request))
    }

    func folders() async throws -> [SharedFolder] {
        var components = URLComponents(
            url: supabaseURL.appending(path: "rest/v1/folders"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "select", value: "id,name"),
            URLQueryItem(name: "order", value: "name.asc"),
        ]
        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        try authorize(&request, supabase: true)
        let folders = try JSONDecoder().decode([SharedFolder].self, from: await send(request))
        return folders.filter { $0.name.caseInsensitiveCompare("Draft") != .orderedSame }
    }

    func cover(for recipe: SharedImportRecipe) async -> ShareCoverOutcome {
        #if DEBUG
        if recipe.warnings.contains("demo_import") { return .notRequested }
        #endif
        let prepare: (Data) throws -> Data = { data in
            try CoverUpload.prepareImportedCover(
                data: data,
                contentTypes: [ShareCover.contentType(of: data)],
                sourceURL: recipe.sourceURL
            )
        }
        let remote: (() async throws -> Data?)? = recipe.imageURL.map { url in
            { try await fetchRemoteCover(url: url, sourceURL: recipe.sourceURL) }
        }
        return await ShareCover.resolve(
            thumbnail: recipe.localThumbnail,
            frame: recipe.localFrame,
            remote: remote,
            prepare: prepare
        )
    }

    private func fetchRemoteCover(url: String, sourceURL: String) async throws -> Data? {
        let request = try apiRequest(path: "v1/import/image", body: ["url": url])
        let (data, response) = try await sendWithResponse(request)
        let mime = response.value(forHTTPHeaderField: "Content-Type")?
            .split(separator: ";", maxSplits: 1).first.map(String.init) ?? ""
        guard let type = UTType(mimeType: mime) else {
            throw ShareImportError.server("The cover image could not be read.")
        }
        return try CoverUpload.prepareImportedCover(data: data, contentTypes: [type], sourceURL: sourceURL)
    }

    func createFolder(named rawName: String) async throws -> SharedFolder {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 60,
              !["draft", "saved"].contains(name.lowercased()) else {
            throw ShareImportError.server("Choose a different folder name.")
        }

        var userRequest = URLRequest(url: supabaseURL.appending(path: "auth/v1/user"))
        try authorize(&userRequest, supabase: true)
        let user = try JSONDecoder().decode(SupabaseUser.self, from: await send(userRequest))

        var folderRequest = URLRequest(url: supabaseURL.appending(path: "rest/v1/folders"))
        folderRequest.httpMethod = "POST"
        folderRequest.httpBody = try encode(NewFolder(userID: user.id, name: name))
        folderRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        folderRequest.setValue("return=representation", forHTTPHeaderField: "Prefer")
        try authorize(&folderRequest, supabase: true)
        let created = try JSONDecoder().decode([SharedFolder].self, from: await send(folderRequest))
        guard let folder = created.first else {
            throw ShareImportError.server("The folder could not be created.")
        }
        return folder
    }

    func save(
        _ recipe: SharedImportRecipe,
        folderID: UUID?,
        cover: Data?,
        coverWarning: String? = nil
    ) async throws -> SharedSaveResult {
        let body = RecipeBody(recipe: recipe, status: recipe.savesAsDraft ? "draft" : "published")
        let request = try apiRequest(path: "v1/recipes", body: body)
        let saved = try JSONDecoder().decode(SavedRecipe.self, from: await send(request))
        var warnings: [String] = coverWarning.map { [$0] } ?? []

        if let folderID {
            do { try await assign(folderID: folderID, to: saved) }
            catch { warnings.append("Saved, but could not add the recipe to the folder.") }
        }
        if let cover {
            do { try await upload(cover: cover, for: saved) }
            catch { warnings.append("Saved, but could not add the cover image.") }
        }
        SharedImportInbox.markSaved(recipeID: saved.id, userID: saved.userID)
        return SharedSaveResult(recipeID: saved.id, userID: saved.userID, warnings: warnings)
    }

    private func assign(folderID: UUID, to recipe: SavedRecipe) async throws {
        var request = URLRequest(url: supabaseURL.appending(path: "rest/v1/recipe_folders"))
        request.httpMethod = "POST"
        request.httpBody = try encode(FolderAssignment(
            recipeID: recipe.id,
            folderID: folderID,
            userID: recipe.userID
        ))
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        try authorize(&request, supabase: true)
        _ = try await send(request)
    }

    private func upload(cover: Data, for recipe: SavedRecipe) async throws {
        let path = CoverUpload.path(userID: recipe.userID, recipeID: recipe.id)
        var request = URLRequest(
            url: supabaseURL.appending(path: "storage/v1/object/recipe-covers/\(path)")
        )
        request.httpMethod = "POST"
        request.httpBody = cover
        request.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        request.setValue("true", forHTTPHeaderField: "x-upsert")
        try authorize(&request, supabase: true)
        _ = try await send(request)

        var components = URLComponents(
            url: supabaseURL.appending(path: "rest/v1/recipes"),
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [URLQueryItem(name: "id", value: "eq.\(recipe.id.uuidString)")]
        var patch = URLRequest(url: components.url!)
        patch.httpMethod = "PATCH"
        patch.httpBody = try JSONEncoder().encode(["cover_path": path])
        patch.setValue("application/json", forHTTPHeaderField: "Content-Type")
        try authorize(&patch, supabase: true)
        _ = try await send(patch)
    }

    private func apiRequest<Body: Encodable>(path: String, body: Body) throws -> URLRequest {
        var request = URLRequest(url: apiURL.appending(path: path))
        request.httpMethod = "POST"
        request.httpBody = try encode(body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        try authorize(&request, supabase: false)
        return request
    }

    private func authorize(_ request: inout URLRequest, supabase: Bool) throws {
        guard let token = accessToken() else {
            throw ShareImportError.signInRequired
        }
        request.timeoutInterval = 45
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if supabase { request.setValue(publishableKey, forHTTPHeaderField: "apikey") }
    }

    private func encode<Body: Encodable>(_ body: Body) throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return try encoder.encode(body)
    }

    private func send(_ request: URLRequest) async throws -> Data {
        try await sendWithResponse(request).0
    }

    private func sendWithResponse(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, rawResponse) = try await session.data(for: request)
        guard let response = rawResponse as? HTTPURLResponse else {
            throw ShareImportError.server("The server did not respond.")
        }
        guard 200..<300 ~= response.statusCode else {
            if response.statusCode == 401 { throw ShareImportError.signInRequired }
            let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: data)
            throw ShareImportError.server(
                envelope?.message ?? "The request failed. Try again in Uni.",
                code: envelope?.code
            )
        }
        return (data, response)
    }

    private struct SavedRecipe: Decodable {
        let id: UUID
        let userID: UUID

        private enum CodingKeys: String, CodingKey {
            case id
            case userID = "user_id"
        }
    }

    private struct SupabaseUser: Decodable {
        let id: UUID
    }

    private struct NewFolder: Encodable {
        let userID: UUID
        let name: String
    }

    private struct FolderAssignment: Encodable {
        let recipeID: UUID
        let folderID: UUID
        let userID: UUID
    }

    private struct ErrorEnvelope: Decodable {
        let code: String?
        let message: String
    }

    private struct RecipeBody: Encodable {
        struct Ingredient: Encodable {
            let id = UUID()
            let text: String
            let quantity: String?
            let unit: String?
        }

        struct Instruction: Encodable {
            let id = UUID()
            let text: String
        }

        let title: String
        let sourceURL: String?
        let sourceName: String?
        let notes: String?
        let status: String
        let origin = "import"
        let ingredients: [Ingredient]
        let instructions: [Instruction]

        init(recipe: SharedImportRecipe, status: String) {
            title = recipe.title ?? ""
            sourceURL = recipe.sourceURL.isEmpty ? nil : recipe.sourceURL
            sourceName = recipe.sourceName
            notes = recipe.notes
            self.status = status
            ingredients = recipe.ingredients.map {
                Ingredient(text: $0.text, quantity: $0.quantity, unit: $0.unit)
            }
            instructions = recipe.instructions.map { Instruction(text: $0) }
        }
    }
}
