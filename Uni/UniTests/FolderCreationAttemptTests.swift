import Foundation
import Testing
@testable import Uni

@MainActor
struct FolderCreationAttemptTests {
    private enum Failure: Error { case create, assign }

    private let folder = Folder(
        id: UUID(), userID: UUID(), name: "Weeknights", createdAt: "2026-10-01T00:00:00Z"
    )

    @Test func assignment_failure_retries_the_same_folder_without_creating_again() async throws {
        let attempt = FolderCreationAttempt()
        var createCount = 0
        var assignedIDs: [UUID] = []
        let create: (String) async throws -> Folder = { _ in
            createCount += 1
            return folder
        }
        let assign: (Folder) async throws -> Void = { destination in
            assignedIDs.append(destination.id)
            if assignedIDs.count <= 2 { throw Failure.assign }
        }

        for _ in 0..<2 {
            do {
                _ = try await attempt.submit(named: "Weeknights", create: create, assign: assign)
                Issue.record("Assignment should fail")
            } catch Failure.assign {}
            #expect(attempt.folder?.id == folder.id)
            #expect(!attempt.isWorking)
        }

        let result = try await attempt.submit(named: "Weeknights", create: create, assign: assign)
        #expect(result?.id == folder.id)
        #expect(createCount == 1)
        #expect(assignedIDs == [folder.id, folder.id, folder.id])
        #expect(!attempt.isWorking)
    }

    @Test func creation_failure_can_retry_with_a_corrected_name() async throws {
        let attempt = FolderCreationAttempt()
        var names: [String] = []
        var assignments = 0
        let create: (String) async throws -> Folder = { name in
            names.append(name)
            if names.count == 1 { throw Failure.create }
            return folder
        }
        let assign: (Folder) async throws -> Void = { _ in assignments += 1 }

        do {
            _ = try await attempt.submit(named: "Draft", create: create, assign: assign)
            Issue.record("Creation should fail")
        } catch Failure.create {}
        #expect(attempt.folder == nil)
        #expect(!attempt.isWorking)
        #expect(assignments == 0)

        let result = try await attempt.submit(named: "Weeknights", create: create, assign: assign)
        #expect(result?.id == folder.id)
        #expect(names == ["Draft", "Weeknights"])
        #expect(assignments == 1)
    }

    @Test func first_submission_creates_and_assigns_once() async throws {
        let attempt = FolderCreationAttempt()
        var events: [String] = []
        let result = try await attempt.submit(
            named: "Weeknights",
            create: { name in
                #expect(name == "Weeknights")
                #expect(attempt.isWorking)
                events.append("create")
                return folder
            },
            assign: { destination in
                #expect(attempt.folder?.id == destination.id)
                #expect(attempt.isWorking)
                events.append("assign")
            }
        )
        #expect(result?.id == folder.id)
        #expect(events == ["create", "assign"])
        #expect(!attempt.isWorking)
    }

    @Test func overlapping_submission_does_not_create_or_assign() async throws {
        let attempt = FolderCreationAttempt()
        _ = try await attempt.submit(
            named: "Weeknights",
            create: { _ in
                let duplicate = try await attempt.submit(
                    named: "Weeknights",
                    create: { _ in
                        Issue.record("Overlapping submission must not create")
                        return folder
                    },
                    assign: { _ in Issue.record("Overlapping submission must not assign") }
                )
                #expect(duplicate == nil)
                #expect(attempt.isWorking)
                return folder
            },
            assign: { _ in }
        )
        #expect(!attempt.isWorking)
    }

    @Test func a_new_attempt_does_not_reuse_a_previous_folder() async throws {
        let first = FolderCreationAttempt()
        _ = try await first.submit(named: "Weeknights", create: { _ in folder }, assign: { _ in })
        let second = FolderCreationAttempt()
        #expect(second.folder == nil)
        var createCount = 0
        _ = try await second.submit(
            named: "Weeknights",
            create: { _ in createCount += 1; return folder },
            assign: { _ in }
        )
        #expect(createCount == 1)
    }
}
