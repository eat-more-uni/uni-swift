import AlarmKit
import Foundation
import SwiftUI
import UserNotifications

/// The alert a timer raises when it ends.
nonisolated struct TimerAlert: Equatable, Sendable {
    let id: UUID
    let seconds: TimeInterval
    let title: String
    let body: String
}

/// Hands timer alerts to the system, which raises them on time even while
/// Uni is suspended or closed. Each returns whether the alert is scheduled;
/// it isn't when the cook declined alerts.
@MainActor
protocol TimerAlerts {
    func start(_ alert: TimerAlert) async -> Bool
    func pause(id: UUID)
    /// Schedules the alert again for the time left.
    func resume(_ alert: TimerAlert) async -> Bool
    func cancel(id: UUID)
    /// Withdraws every alert Uni has scheduled.
    func cancelAll()
}

/// AlarmKit where the system has it, so a timer sounds through silent mode
/// and Focus; local notifications before iOS 26, or when the cook declines
/// alarms.
@MainActor
final class SystemTimerAlerts: TimerAlerts {
    private let notifications = NotificationTimerAlerts()
    private let alarms: (any TimerAlerts)?
    /// Timers whose alert went to notifications instead of AlarmKit.
    private var notified: Set<UUID> = []

    init() {
        if #available(iOS 26.0, *), !ProcessInfo.processInfo.isiOSAppOnMac {
            alarms = AlarmTimerAlerts()
        } else {
            alarms = nil
        }
    }

    func start(_ alert: TimerAlert) async -> Bool {
        if let alarms, await alarms.start(alert) {
            notified.remove(alert.id)
            return true
        }
        notified.insert(alert.id)
        return await notifications.start(alert)
    }

    func pause(id: UUID) {
        handler(for: id).pause(id: id)
    }

    func resume(_ alert: TimerAlert) async -> Bool {
        await handler(for: alert.id).resume(alert)
    }

    func cancel(id: UUID) {
        handler(for: id).cancel(id: id)
        notified.remove(id)
    }

    func cancelAll() {
        alarms?.cancelAll()
        notifications.cancelAll()
        notified.removeAll()
    }

    private func handler(for id: UUID) -> any TimerAlerts {
        notified.contains(id) ? notifications : (alarms ?? notifications)
    }
}

/// A system countdown per timer. AlarmKit pauses and resumes it itself.
@available(iOS 26.0, *)
@MainActor
final class AlarmTimerAlerts: TimerAlerts {
    private nonisolated struct Metadata: AlarmMetadata {}

    private let manager = AlarmManager.shared

    func start(_ alert: TimerAlert) async -> Bool {
        guard await isAuthorized() else { return false }
        let presentation: AlarmPresentation
        if #available(iOS 26.1, *) {
            presentation = AlarmPresentation(alert: .init(title: LocalizedStringResource(stringLiteral: alert.title)))
        } else {
            presentation = AlarmPresentation(alert: .init(
                title: LocalizedStringResource(stringLiteral: alert.title),
                stopButton: AlarmButton(text: "Done", textColor: .white, systemImageName: "checkmark")
            ))
        }
        let attributes = AlarmAttributes<Metadata>(presentation: presentation, tintColor: UniColor.terracotta)
        do {
            _ = try await manager.schedule(
                id: alert.id,
                configuration: .timer(duration: max(1, alert.seconds), attributes: attributes)
            )
            return true
        } catch {
            return false
        }
    }

    func pause(id: UUID) {
        try? manager.pause(id: id)
    }

    func resume(_ alert: TimerAlert) async -> Bool {
        (try? manager.resume(id: alert.id)) != nil
    }

    func cancel(id: UUID) {
        try? manager.cancel(id: id)
    }

    func cancelAll() {
        for alarm in (try? manager.alarms) ?? [] {
            try? manager.cancel(id: alarm.id)
        }
    }

    private func isAuthorized() async -> Bool {
        switch manager.authorizationState {
        case .authorized: return true
        case .denied: return false
        case .notDetermined: return (try? await manager.requestAuthorization()) == .authorized
        @unknown default: return false
        }
    }
}

/// A local notification per timer. Pausing withdraws it; resuming schedules
/// it again for the time left.
@MainActor
final class NotificationTimerAlerts: TimerAlerts {
    private let center = UNUserNotificationCenter.current()

    func start(_ alert: TimerAlert) async -> Bool {
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return false }
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.body
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, alert.seconds), repeats: false)
        do {
            try await center.add(UNNotificationRequest(identifier: Self.identifier(alert.id), content: content, trigger: trigger))
            return true
        } catch {
            return false
        }
    }

    func pause(id: UUID) {
        cancel(id: id)
    }

    func resume(_ alert: TimerAlert) async -> Bool {
        await start(alert)
    }

    func cancel(id: UUID) {
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier(id)])
        center.removeDeliveredNotifications(withIdentifiers: [Self.identifier(id)])
    }

    func cancelAll() {
        Task {
            let pending = await center.pendingNotificationRequests()
                .map(\.identifier)
                .filter { $0.hasPrefix(Self.prefix) }
            center.removePendingNotificationRequests(withIdentifiers: pending)
        }
    }

    /// Timer notifications share a prefix, so clearing them leaves Uni's
    /// other notifications alone.
    private static let prefix = "cook-timer-"

    private static func identifier(_ id: UUID) -> String {
        prefix + id.uuidString
    }
}
