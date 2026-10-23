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
        content.title = "See your new recipe!"
        content.body = "Tap to open it in Uni."
        content.sound = .default
        content.userInfo = ["recipe_id": recipeID.uuidString]
        let request = UNNotificationRequest(
            identifier: "uni-saved-recipe-\(recipeID.uuidString)",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)
        )
        do {
            try await center.add(request)
            return true
        } catch {
            return false
        }
    }
}
