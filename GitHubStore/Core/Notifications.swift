import Foundation
import UserNotifications

/// 本地通知中心。必须设置 delegate，否则 App 在前台时系统不会弹横幅，
/// 这是此前「写了通知却从没收到弹窗」的主要原因之一。
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound, .badge]
    }
}

enum Notifications {
    static func configure() {
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    static func requestAuthorization() async -> Bool {
        configure()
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
        content.body = "新版本 \(tag) 已发布，点开查看并下载。"
        content.sound = .default
        content.userInfo = ["repo": repoFullName]
        let request = UNNotificationRequest(
            identifier: "release-\(repoFullName)-\(tag)",
            content: content,
            trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    /// 设置页「发送测试通知」：验证权限与横幅是否正常。
    static func notifyTest() {
        let content = UNMutableNotificationContent()
        content.title = "GitHub 商店通知正常"
        content.body = "以后关注的仓库有新版，会像这样弹窗提醒。"
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "test-\(Date().timeIntervalSince1970)",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false))
        UNUserNotificationCenter.current().add(request)
    }
}
