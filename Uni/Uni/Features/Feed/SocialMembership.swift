import Foundation
import Observation
import SwiftUI

nonisolated enum RecipeAudienceDefault: String, CaseIterable, Decodable, Sendable {
    case `private`, `public`
    var title: String { rawValue.capitalized }
}

nonisolated enum MealAudienceDefault: String, CaseIterable, Decodable, Sendable {
    case friends, `public`
    var title: String { rawValue.capitalized }
}

nonisolated struct SocialAudienceDefaults: Equatable, Sendable {
    var recipe: RecipeAudienceDefault
    var meal: MealAudienceDefault
    static let firstEnrollment = Self(recipe: .public, meal: .public)
}

nonisolated struct SocialIdentity: Decodable, Equatable, Sendable {
    let handle: String
    let displayName: String

    enum CodingKeys: String, CodingKey {
        case handle
        case displayName = "display_name"
    }
}

nonisolated struct SocialMemberProfile: Decodable, Equatable, Sendable {
    let id: UUID
    let handle: String
    let displayName: String
    let avatarPath: String?
    var recipeAudienceDefault: RecipeAudienceDefault
    var mealAudienceDefault: MealAudienceDefault

    var defaults: SocialAudienceDefaults {
        get { .init(recipe: recipeAudienceDefault, meal: mealAudienceDefault) }
        set {
            recipeAudienceDefault = newValue.recipe
            mealAudienceDefault = newValue.meal
        }
    }

    var cook: SocialCook { .init(id: id, handle: handle, displayName: displayName) }

    enum CodingKeys: String, CodingKey {
        case id, handle
        case displayName = "display_name"
        case avatarPath = "avatar_path"
        case recipeAudienceDefault = "recipe_audience_default"
        case mealAudienceDefault = "meal_audience_default"
    }
}

nonisolated struct SocialRules: Equatable, Sendable {
    let version: Int
    let communityRules: String
    let terms: String
}

nonisolated enum SocialMembershipState: Equatable, Sendable {
    case unavailable
    case needsEnrollment(version: Int, existing: SocialIdentity?)
    case eligible(SocialMemberProfile)
}

nonisolated enum SocialMembershipError: Error {
    case unavailable, handleTaken, rulesChanged
}

struct SocialMembershipServices {
    let load: (UUID) async throws -> SocialMembershipState
    let rules: (Int) -> SocialRules?
    let stageAvatar: (UUID, Data) async throws -> String
    let downloadAvatar: (UUID, String) async throws -> Data
    let enroll: (UUID, SocialIdentity, Int, String?) async throws -> UUID
    let setDefaults: (UUID, SocialAudienceDefaults) async throws -> Void
}

@Observable
final class SocialEnrollmentDraft {
    enum Step { case identity, photo, rules }

    let existing: SocialIdentity?
    var name = ""
    var handle = ""
    var step: Step
    var avatar: Data? {
        didSet { stagedAvatarPath = nil }
    }
    var stagedAvatarPath: String?
    var error: String?
    var handleError: String?

    init(existing: SocialIdentity?) {
        self.existing = existing
        step = existing == nil ? .identity : .rules
    }

    var suggestedHandle: String {
        let candidate = normalizedHandle(name.replacingOccurrences(of: " ", with: "_"))
        let suggestion = String(candidate.utf8.filter(Self.isHandleByte).prefix(30).map { Character(UnicodeScalar($0)) })
        return suggestion.count >= 3 ? suggestion : "uni_cook"
    }

    var identity: SocialIdentity? {
        if let existing { return existing }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanHandle = normalizedHandle(handle.isEmpty ? suggestedHandle : handle)
        guard (1...60).contains(cleanName.unicodeScalars.count),
              (3...30).contains(cleanHandle.utf8.count),
              cleanHandle.utf8.allSatisfy(Self.isHandleByte) else { return nil }
        return .init(handle: cleanHandle, displayName: cleanName)
    }

    private func normalizedHandle(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(with: Locale(identifier: "en_US_POSIX"))
    }

    private static func isHandleByte(_ byte: UInt8) -> Bool {
        (97...122).contains(byte) || (48...57).contains(byte) || byte == 95
    }
}

@Observable
final class SocialMembership {
    let services: SocialMembershipServices
    private(set) var accountID: UUID?
    private(set) var state = SocialMembershipState.unavailable
    private(set) var draft: SocialEnrollmentDraft?
    private(set) var offeredEnrollment = false
    private(set) var isSaving = false
    private var epoch = UUID()
    private var readID = UUID()

    init(services: SocialMembershipServices) { self.services = services }

    var profile: SocialMemberProfile? {
        if case .eligible(let profile) = state { return profile }
        return nil
    }

    var eligibleAccountID: UUID? { profile == nil ? nil : accountID }

    var enrollmentRules: SocialRules? {
        guard case .needsEnrollment(let version, _) = state,
              let rules = services.rules(version), rules.version == version else { return nil }
        return rules
    }

    func transition(to account: UUID?) {
        guard account != accountID else { return }
        suspend()
        accountID = account
        draft = nil
        offeredEnrollment = false
    }

    func suspend() {
        epoch = UUID()
        state = .unavailable
        isSaving = false
    }

    func monitor(account: UUID) async {
        while !Task.isCancelled, accountID == account {
            await refresh(account: account)
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
        }
    }

    func refresh(account: UUID) async {
        guard !Task.isCancelled, accountID == account, !isSaving else { return }
        let request = UUID()
        let generation = epoch
        readID = request
        do {
            let result = try await services.load(account)
            guard isCurrent(account, generation), readID == request else { return }
            apply(result)
        } catch {
            guard isCurrent(account, generation), readID == request else { return }
            state = .unavailable
        }
    }

    func openEnrollment() {
        guard enrollmentRules != nil,
              case .needsEnrollment(_, let existing) = state else { return }
        offeredEnrollment = true
        if draft == nil { draft = SocialEnrollmentDraft(existing: existing) }
    }

    func accept(_ rules: SocialRules) async -> Bool {
        guard let account = accountID, let draft, let identity = draft.identity,
              enrollmentRules == rules, !isSaving else { return false }
        let generation = beginSave()
        defer { finishSave(generation) }
        draft.error = nil
        do {
            if let avatar = draft.avatar, draft.stagedAvatarPath == nil {
                let path = try await services.stageAvatar(account, avatar)
                guard isCurrent(account, generation) else { return false }
                draft.stagedAvatarPath = path
            }
            let id = try await services.enroll(account, identity, rules.version, draft.stagedAvatarPath)
            guard isCurrent(account, generation) else { return false }
            let result = try await services.load(account)
            guard isCurrent(account, generation) else { return false }
            guard case .eligible(let profile) = result, profile.id == id else {
                apply(result)
                return false
            }
            apply(result)
            return true
        } catch {
            guard isCurrent(account, generation) else { return false }
            switch error as? SocialMembershipError {
            case .handleTaken:
                draft.step = .identity
                draft.handleError = "That handle is taken. Try another."
            case .rulesChanged:
                draft.error = "The rules changed. Review the current version before joining."
                finishSave(generation)
                await refresh(account: account)
            default:
                draft.error = "Couldn’t confirm your profile. Try again or continue to Kitchen."
            }
            return false
        }
    }

    func saveDefaults(_ defaults: SocialAudienceDefaults) async throws {
        guard let account = accountID, var profile, !isSaving else { throw SocialMembershipError.unavailable }
        let generation = beginSave()
        defer { finishSave(generation) }
        try await services.setDefaults(account, defaults)
        guard isCurrent(account, generation) else { throw CancellationError() }
        profile.defaults = defaults
        state = .eligible(profile)
    }

    private func apply(_ result: SocialMembershipState) {
        state = result
        switch result {
        case .unavailable, .eligible:
            draft = nil
        case .needsEnrollment(_, let existing):
            if let draft, draft.existing != existing {
                self.draft = SocialEnrollmentDraft(existing: existing)
            }
        }
    }

    private func beginSave() -> UUID {
        readID = UUID()
        isSaving = true
        return epoch
    }

    private func finishSave(_ generation: UUID) {
        if generation == epoch { isSaving = false }
    }

    private func isCurrent(_ account: UUID, _ generation: UUID) -> Bool {
        !Task.isCancelled && epoch == generation && accountID == account
    }
}

extension EnvironmentValues {
    @Entry var socialMembership: SocialMembership? = nil
}
