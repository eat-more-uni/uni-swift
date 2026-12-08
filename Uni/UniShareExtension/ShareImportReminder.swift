import Foundation
import UserNotifications

enum ShareImportReminder {
    static func schedule(recipeID: UUID) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let allowed: Bool
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            allowed = true
        case .notDetermined:
            allowed = (try? await center.requestAuthorization(options: [.alert, .sound])) == true
        default:
            allowed = false
        }
        guard allowed else { return false }

        let content = UNMutableNotificationContent()
        content.title = "Review your draft"
        content.body = "Tap to review and publish it in Uni."
        content.sound = .default
        content.userInfo = ["recipe_id": recipeID.uuidString]
        let request = UNNotificationRequest(
            identifier: "uni-saved-recipe-\(recipeID.uuidString)",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        )
        do {
            try await center.add(request)
            return true
        } catch {
            return false
        }
    }
}
