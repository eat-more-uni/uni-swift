import Foundation
import Testing
@testable import Uni

private let savedID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A0")!
private let weeknightsID = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!

private func folder(_ id: UUID, _ name: String) -> Folder {
    try! JSONDecoder().decode(
        Folder.self,
        from: Data(#"{"id":"\#(id.uuidString)","user_id":"00000000-0000-0000-0000-000000000002","name":"\#(name)","created_at":"2026-10-01T00:00:00Z"}"#.utf8)
    )
}

private let folders = [folder(weeknightsID, "Weeknights"), folder(savedID, "Saved")]

struct FolderMembershipTests {
    @Test func bookmarking_an_unfiled_recipe_saves_it() {
        #expect(FolderMembership.folderToSaveOnOpen(folderIDs: [], folders: folders) == savedID)
    }

    @Test func bookmarking_a_filed_recipe_adds_nothing() {
        #expect(FolderMembership.folderToSaveOnOpen(folderIDs: [weeknightsID], folders: folders) == nil)
    }

    @Test func bookmarking_without_a_saved_folder_adds_nothing() {
        #expect(FolderMembership.folderToSaveOnOpen(folderIDs: [], folders: [folder(weeknightsID, "Weeknights")]) == nil)
    }

    @Test func assigning_twice_keeps_one_membership() {
        let assigned = FolderMembership.setting(weeknightsID, assigned: true, in: [savedID])
        #expect(assigned == [savedID, weeknightsID])
        #expect(FolderMembership.setting(weeknightsID, assigned: true, in: assigned) == assigned)
    }

    @Test func undoing_an_assignment_preserves_other_successful_assignments() {
        let assigned = FolderMembership.setting(savedID, assigned: true, in: [])
        let afterOtherWrite = FolderMembership.setting(weeknightsID, assigned: true, in: assigned)
        #expect(FolderMembership.setting(savedID, assigned: false, in: afterOtherWrite) == [weeknightsID])
    }

    @Test func undoing_a_removal_preserves_other_successful_removals() {
        let removed = FolderMembership.setting(savedID, assigned: false, in: [savedID, weeknightsID])
        let afterOtherWrite = FolderMembership.setting(weeknightsID, assigned: false, in: removed)
        #expect(FolderMembership.setting(savedID, assigned: true, in: afterOtherWrite) == [savedID])
    }
}
