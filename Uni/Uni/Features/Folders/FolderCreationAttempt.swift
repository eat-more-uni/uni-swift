import Foundation
import Observation

/// Keeps a successful create separate from a retryable recipe assignment.
@MainActor
@Observable
final class FolderCreationAttempt {
    private(set) var folder: Folder?
    private(set) var isWorking = false

    /// Returns nil if another submission is already in flight. A failed
    /// assignment keeps the folder so retrying cannot create another one.
    func submit(
        named name: String,
        create: (String) async throws -> Folder,
        assign: (Folder) async throws -> Void
    ) async throws -> Folder? {
        guard !isWorking else { return nil }
        isWorking = true
        defer { isWorking = false }

        let destination: Folder
        if let folder {
            destination = folder
        } else {
            destination = try await create(name)
            folder = destination
        }
        try await assign(destination)
        return destination
    }
}
