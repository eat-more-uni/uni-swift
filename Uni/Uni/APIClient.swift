import Foundation
import Supabase

nonisolated enum RecipeError: Error {
    case conflict
    case incomplete([String])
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
        try await send(
            method: "PUT",
            path: "v1/recipes/\(recipe.id.uuidString)",
            body: RecipeUpdate(recipe: recipe)
        )
    }

    private func send<Response: Decodable, Body: Encodable>(
        method: String,
        path: String,
        body: Body
    ) async throws -> Response {
        do {
            var request = URLRequest(url: baseURL.appending(path: path))
            request.httpMethod = method
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(try await accessToken())", forHTTPHeaderField: "Authorization")
            let encoder = JSONEncoder()
            encoder.keyEncodingStrategy = .convertToSnakeCase
            request.httpBody = try encoder.encode(body)

            let (data, response) = try await session.data(for: request)
            guard let response = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            guard 200..<300 ~= response.statusCode else {
                throw RecipeError.response(statusCode: response.statusCode, data: data)
            }
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw RecipeError.wrapping(error)
        }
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

nonisolated private struct RecipeUpdate: Encodable {
    let title: String
    let sourceURL: String?
    let sourceName: String?
    let notes: String?
    let status: RecipeStatus
    let ingredients: [IngredientUpdate]
    let instructions: [InstructionUpdate]
    let expectedVersion: Int

    init(recipe: Recipe) {
        title = recipe.title
        sourceURL = recipe.sourceURL
        sourceName = recipe.sourceName
        notes = recipe.notes
        status = recipe.status
        ingredients = recipe.ingredients.map(IngredientUpdate.init)
        instructions = recipe.instructions.map(InstructionUpdate.init)
        expectedVersion = recipe.version
    }
}

nonisolated private struct IngredientUpdate: Encodable {
    let text: String
    let quantity: String?
    let unit: String?

    init(_ ingredient: Ingredient) {
        text = ingredient.text
        quantity = ingredient.quantity
        unit = ingredient.unit
    }
}

nonisolated private struct InstructionUpdate: Encodable {
    let text: String

    init(_ instruction: Instruction) {
        text = instruction.text
    }
}
