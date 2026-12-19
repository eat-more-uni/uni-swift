import Foundation
import Supabase

nonisolated enum RecipeError: Error {
    case conflict
    case incomplete([String])
    case importFailed(ImportFailure)
    case mealPublish(code: String, message: String)
    case offline
    case unauthorized
    case unknown(Error)

    static func response(statusCode: Int, data: Data) -> RecipeError {
        if statusCode == 401 {
            return .unauthorized
        }

        let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: data)
        switch envelope?.code {
        case "conflict":
            return .conflict
        case "incomplete":
            return .incomplete(envelope?.missing ?? [])
        case let code? where code.hasPrefix("meal_"):
            return .mealPublish(code: code, message: envelope?.message ?? "Meal posting is unavailable.")
        case let code? where ImportFailure.codes.contains(code):
            return .importFailed(
                ImportFailure(
                    code: code,
                    message: envelope?.message ?? "The recipe could not be imported."
                )
            )
        default:
            let message = envelope?.message ?? "The server returned an error."
            return .unknown(ServerError(message: message))
        }
    }

    static func wrapping(_ error: Error) -> RecipeError {
        if let recipeError = error as? RecipeError {
            return recipeError
        }

        let code = (error as? URLError)?.code
        let offlineCodes: Set<URLError.Code> = [
            .cannotConnectToHost,
            .cannotFindHost,
            .dataNotAllowed,
            .dnsLookupFailed,
            .internationalRoamingOff,
            .networkConnectionLost,
            .notConnectedToInternet,
            .timedOut,
        ]
        return code.map(offlineCodes.contains) == true ? .offline : .unknown(error)
    }
}

extension RecipeError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .conflict:
            "This recipe changed. Reload it and try again."
        case .incomplete:
            "This recipe is not ready to publish."
        case .importFailed(let failure):
            failure.message
        case .mealPublish(_, let message):
            message
        case .offline:
            "You appear to be offline. Check your connection and try again."
        case .unauthorized:
            "Your session expired. Sign in again."
        case .unknown(let error):
            error.localizedDescription
        }
    }
}

struct APIClient {
    private let baseURL: URL
    private let session: URLSession
    private let accessToken: () async throws -> String

    init(
        baseURL: URL,
        session: URLSession = .shared,
        accessToken: @escaping () async throws -> String = {
            try await supabase.auth.session.accessToken
        }
    ) {
        self.baseURL = baseURL
        self.session = session
        self.accessToken = accessToken
    }

    func update(_ recipe: Recipe) async throws -> Recipe {
        try await update(
            id: recipe.id,
            expectedVersion: recipe.version,
            values: RecipeWrite(recipe: recipe)
        )
    }

    func create(_ values: RecipeWrite) async throws -> Recipe {
        try await send(
            method: "POST",
            path: "v1/recipes",
            body: values
        )
    }

    /// New annotations for a draft's instructions. Sends the draft as a save
    /// would; nothing is saved.
    func findAnnotations(in draft: RecipeWrite) async throws -> [FoundAnnotation] {
        let found: FoundAnnotations = try await send(
            method: "POST",
            path: "v1/annotations/parse",
            body: draft
        )
        return found.annotations
    }

    func importRecipe(from url: String) async throws -> ImportedRecipe {
        try await send(
            method: "POST",
            path: "v1/import",
            body: ImportRequest(url: url)
        )
    }

    func importRecipe(text: String, sourceURL: String?) async throws -> ImportedRecipe {
        try await send(
            method: "POST",
            path: "v1/import/text",
            body: TextImportRequest(text: text, sourceURL: sourceURL)
        )
    }

    func importCover(from url: String) async throws -> ImportedCover {
        let (data, response) = try await sendData(
            method: "POST",
            path: "v1/import/image",
            body: ImportRequest(url: url)
        )
        return ImportedCover(
            data: data,
            contentType: response.value(forHTTPHeaderField: "Content-Type") ?? ""
        )
    }

    func update(
        id: UUID,
        expectedVersion: Int,
        values: RecipeWrite
    ) async throws -> Recipe {
        try await send(
            method: "PUT",
            path: "v1/recipes/\(id.uuidString)",
            body: RecipeUpdate(values: values, expectedVersion: expectedVersion)
        )
    }

    func delete(id: UUID, expectedVersion: Int) async throws {
        let _: RecipeDeleteResponse = try await send(
            method: "DELETE",
            path: "v1/recipes/\(id.uuidString)",
            body: RecipeDeleteRequest(expectedVersion: expectedVersion)
        )
    }

    func deleteAccount() async throws {
        let _: AccountDeleteResponse = try await send(
            method: "DELETE",
            path: "v1/account",
            body: AccountDeleteRequest()
        )
    }

    func mealRecipePreview(id: UUID) async throws -> MealRecipePreview {
        let (data, _) = try await sendData(
            method: "GET", path: "v1/social/kitchen-recipes/\(id.uuidString)/meal-preview",
            body: nil as EmptyRequest?
        )
        return try JSONDecoder().decode(MealRecipePreview.self, from: data)
    }

    func publishMeal(_ submission: MealSubmission) async throws -> UUID {
        let result: MealPublishResponse = try await send(method: "POST", path: "v1/social/meals", body: submission)
        return result.mealID
    }

    private func send<Response: Decodable, Body: Encodable>(
        method: String,
        path: String,
        body: Body
    ) async throws -> Response {
        do {
            let (data, _) = try await sendData(method: method, path: path, body: body)
            return try JSONDecoder().decode(Response.self, from: data)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw RecipeError.wrapping(error)
        }
    }

    private func sendData<Body: Encodable>(
        method: String,
        path: String,
        body: Body?
    ) async throws -> (Data, HTTPURLResponse) {
        do {
            var request = URLRequest(url: baseURL.appending(path: path))
            request.httpMethod = method
            request.setValue(
                "Bearer \(try await accessToken())",
                forHTTPHeaderField: "Authorization"
            )
            if let body {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                let encoder = JSONEncoder()
                encoder.keyEncodingStrategy = .convertToSnakeCase
                request.httpBody = try encoder.encode(body)
            }

            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            guard 200..<300 ~= response.statusCode else {
                throw RecipeError.response(statusCode: response.statusCode, data: data)
            }
            return (data, response)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw RecipeError.wrapping(error)
        }
    }
}

nonisolated private struct EmptyRequest: Encodable {}

nonisolated private struct MealPublishResponse: Decodable {
    let mealID: UUID

    enum CodingKeys: String, CodingKey { case mealID = "meal_id" }
}

nonisolated struct ImportedCover {
    let data: Data
    let contentType: String
}

nonisolated struct ImportFailure: Error, Equatable {
    static let codes: Set<String> = [
        "invalid_url",
        "blocked_address",
        "fetch_failed",
        "too_large",
        "timeout",
        "no_recipe_found",
        "multiple_recipes",
        "post_unavailable",
        "social_unavailable",
        "web_unavailable",
        "unsafe_source",
        "screening_unavailable",
        "quota_exhausted",
        "extraction_failed",
        "upstream_error",
        "site_blocked",
    ]

    let code: String
    let message: String

    var isRetryable: Bool {
        ["fetch_failed", "timeout", "upstream_error", "screening_unavailable"].contains(code)
    }
}

nonisolated private struct ImportRequest: Encodable {
    let url: String
}

nonisolated private struct TextImportRequest: Encodable {
    let text: String
    let sourceURL: String?

    private enum CodingKeys: String, CodingKey {
        case text
        case sourceURL = "source_url"
    }
}

nonisolated private struct ErrorEnvelope: Decodable {
    let code: String
    let message: String
    let missing: [String]?
}

nonisolated private struct ServerError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

nonisolated struct RecipeWrite: Encodable {
    let title: String
    let sourceURL: String?
    let sourceName: String?
    let notes: String?
    let status: RecipeStatus
    let tags: [String]
    let ingredients: [IngredientWrite]
    let instructions: [InstructionWrite]

    init(
        title: String,
        sourceURL: String?,
        sourceName: String?,
        notes: String?,
        status: RecipeStatus,
        tags: [String] = [],
        ingredients: [IngredientWrite],
        instructions: [InstructionWrite]
    ) {
        self.title = title
        self.sourceURL = sourceURL
        self.sourceName = sourceName
        self.notes = notes
        self.status = status
        self.tags = tags
        self.ingredients = ingredients
        self.instructions = instructions
    }

    init(recipe: Recipe) {
        title = recipe.title
        sourceURL = recipe.sourceURL
        sourceName = recipe.sourceName
        notes = recipe.notes
        status = recipe.status
        tags = recipe.tags
        ingredients = recipe.ingredients.map(IngredientWrite.init)
        instructions = recipe.instructions.map(InstructionWrite.init)
    }
}

nonisolated struct IngredientWrite: Encodable {
    /// The ingredient's lasting ID: the stored one, or one the app made when
    /// the cook added it. Annotations link to it.
    let id: UUID
    let text: String
    let quantity: String?
    let unit: String?

    init(id: UUID, text: String, quantity: String?, unit: String?) {
        self.id = id
        self.text = text
        self.quantity = quantity
        self.unit = unit
    }

    init(_ ingredient: Ingredient) {
        id = ingredient.id
        text = ingredient.text
        quantity = ingredient.quantity
        unit = ingredient.unit
    }
}

nonisolated struct InstructionWrite: Encodable {
    /// The instruction's lasting ID, kept the way an ingredient's is.
    let id: UUID
    let text: String
    let annotations: [InstructionAnnotation]

    init(id: UUID, text: String, annotations: [InstructionAnnotation] = []) {
        self.id = id
        self.text = text
        self.annotations = annotations
    }

    init(_ instruction: Instruction) {
        id = instruction.id
        text = instruction.text
        annotations = instruction.annotations
    }
}

nonisolated private struct RecipeUpdate: Encodable {
    let title: String
    let sourceURL: String?
    let sourceName: String?
    let notes: String?
    let status: RecipeStatus
    let tags: [String]
    let ingredients: [IngredientWrite]
    let instructions: [InstructionWrite]
    let expectedVersion: Int

    init(values: RecipeWrite, expectedVersion: Int) {
        title = values.title
        sourceURL = values.sourceURL
        sourceName = values.sourceName
        notes = values.notes
        status = values.status
        tags = values.tags
        ingredients = values.ingredients
        instructions = values.instructions
        self.expectedVersion = expectedVersion
    }
}

nonisolated struct RecipeDeleteRequest: Encodable {
    let expectedVersion: Int
}

nonisolated private struct RecipeDeleteResponse: Decodable {
    let id: UUID
    let deleted: Bool
}

nonisolated private struct AccountDeleteRequest: Encodable {}

nonisolated private struct AccountDeleteResponse: Decodable {
    let deleted: Bool
}
