import Foundation
import Observation

/// Lets only one folder creation run at a time, so rapid submits can't
/// create duplicates.
@MainActor
@Observable
final class FolderCreationAttempt {
    private(set) var isWorking = false

    /// Returns nil if another submission is already in flight.
    func submit(
        named name: String,
        create: (String) async throws -> Folder
    ) async throws -> Folder? {
        guard !isWorking else { return nil }
        isWorking = true
        defer { isWorking = false }
        return try await create(name)
    }
}
