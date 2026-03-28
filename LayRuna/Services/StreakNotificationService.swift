//
//  StreakNotificationService.swift
//  LayRuna
//
//  Schedules local notifications so users don't lose their streak.
//  Respects Settings → Notifications → Streak reminders.
//

import Foundation
import UserNotifications

@MainActor
final class StreakNotificationService {
    static let shared = StreakNotificationService()
    
    private let categoryIdentifier = "STREAK_REMINDER"
    private let requestIdentifier = "layruna_streak_reminder"
    
    private init() {}
    
    /// Call at app launch to request permission and schedule/cancel based on user preference.
    func configure() {
        Task {
            // Default to true if never set (matches Settings @AppStorage default)
            let enabled: Bool
            if UserDefaults.standard.object(forKey: "streakReminders") == nil {
                UserDefaults.standard.set(true, forKey: "streakReminders")
                enabled = true
            } else {
                enabled = UserDefaults.standard.bool(forKey: "streakReminders")
            }
            if enabled {
                await requestPermissionIfNeeded()
                await scheduleDailyReminder()
            } else {
                cancelStreakReminder()
            }
        }
    }
    
    /// Call when user toggles "Streak reminders" in Settings.
    func setStreakReminders(enabled: Bool) {
        Task {
            if enabled {
                await requestPermissionIfNeeded()
                await scheduleDailyReminder()
            } else {
                cancelStreakReminder()
            }
        }
    }
    
    private func requestPermissionIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined:
            let granted = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            if granted == true {
                print("🔔 Streak reminder: notification permission granted")
            }
        case .authorized, .provisional:
            break
        case .denied:
            print("🔔 Streak reminder: notifications denied")
        case .ephemeral:
            break
        @unknown default:
            break
        }
    }
    
    /// Schedules a daily notification at 8:00 PM local time so the user can keep their streak.
    private func scheduleDailyReminder() async {
        cancelStreakReminder()
        
        let content = UNMutableNotificationContent()
        content.title = "streak_notification.title".localized
        content.body = "streak_notification.body".localized
        content.sound = .default
        content.categoryIdentifier = categoryIdentifier
        
        var dateComponents = DateComponents()
        dateComponents.hour = 20
        dateComponents.minute = 0
        
        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
        let request = UNNotificationRequest(identifier: requestIdentifier, content: content, trigger: trigger)
        
        do {
            try await UNUserNotificationCenter.current().add(request)
            print("🔔 Streak reminder scheduled daily at 8:00 PM")
        } catch {
            print("🔔 Failed to schedule streak reminder: \(error)")
        }
    }
    
    private func cancelStreakReminder() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [requestIdentifier])
    }
}
