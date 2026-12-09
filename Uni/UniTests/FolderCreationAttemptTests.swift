import Foundation
import Testing
@testable import Uni

@MainActor
struct FolderCreationAttemptTests {
    private enum Failure: Error { case create }

    private let folder = Folder(
        id: UUID(), userID: UUID(), name: "Weeknights", createdAt: "2026-10-01T00:00:00Z"
    )

    @Test func submission_creates_the_named_folder_once() async throws {
        let attempt = FolderCreationAttempt()
        var names: [String] = []
        let result = try await attempt.submit(named: "Weeknights") { name in
            #expect(attempt.isWorking)
            names.append(name)
            return folder
        }
        #expect(result?.id == folder.id)
        #expect(names == ["Weeknights"])
        #expect(!attempt.isWorking)
    }

    @Test func creation_failure_allows_a_corrected_submission() async throws {
        let attempt = FolderCreationAttempt()
        var names: [String] = []
        let create: (String) async throws -> Folder = { name in
            names.append(name)
            if names.count == 1 { throw Failure.create }
            return folder
        }

        do {
            _ = try await attempt.submit(named: "Draft", create: create)
            Issue.record("Creation should fail")
        } catch Failure.create {}
        #expect(!attempt.isWorking)

        let result = try await attempt.submit(named: "Weeknights", create: create)
        #expect(result?.id == folder.id)
        #expect(names == ["Draft", "Weeknights"])
    }

    @Test func overlapping_submission_does_not_create() async throws {
        let attempt = FolderCreationAttempt()
        _ = try await attempt.submit(named: "Weeknights") { _ in
            let duplicate = try await attempt.submit(named: "Weeknights") { _ in
                Issue.record("Overlapping submission must not create")
                return folder
            }
            #expect(duplicate == nil)
            return folder
        }
        #expect(!attempt.isWorking)
    }
}
