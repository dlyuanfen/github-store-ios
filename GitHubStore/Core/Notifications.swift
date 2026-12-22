import Foundation
import UserNotifications

enum Notifications {
    static func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        default:
            return (try? await center.requestAuthorization(options: [.alert, .badge, .sound]))
                ?? false
        }
    }

    static func notifyNewRelease(repoFullName: String, tag: String) {
        let content = UNMutableNotificationContent()
        content.title = "\(repoFullName) 有新版"
        content.body = "新版本 \(tag) 已发布，点开下载。"
        content.sound = .default
        content.userInfo = ["repo": repoFullName]
        let request = UNNotificationRequest(
            identifier: "release-\(repoFullName)-\(tag)",
            content: content,
            trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
