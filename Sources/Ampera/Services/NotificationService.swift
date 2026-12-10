import Foundation
import UserNotifications

/// 系統通知的薄封裝：未以 .app 執行（CLI / 預覽）時自動停用，永不讓通知失敗影響控制流程。
@MainActor
final class NotificationService {
    static let enabledDefaultsKey = "notificationsEnabled"

    private(set) var authorizationDenied = false

    var isEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: Self.enabledDefaultsKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: Self.enabledDefaultsKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: Self.enabledDefaultsKey) }
    }

    var isBundledApp: Bool {
        Bundle.main.bundlePath.hasSuffix(".app") && Bundle.main.bundleIdentifier != nil
    }

    func requestAuthorizationIfNeeded() async -> Bool {
        guard isBundledApp else { return false }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional:
            return true
        case .denied:
            authorizationDenied = true
            return false
        case .notDetermined:
            do {
                let granted = try await center.requestAuthorization(options: [.alert, .sound])
                authorizationDenied = !granted
                return granted
            } catch {
                authorizationDenied = true
                return false
            }
        @unknown default:
            return false
        }
    }

    func notify(title: String, body: String) {
        guard isEnabled, isBundledApp else { return }
        Task { [weak self] in
            guard let self else { return }
            guard await self.requestAuthorizationIfNeeded() else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let request = UNNotificationRequest(identifier: UUID().uuidString,
                                                content: content,
                                                trigger: nil)
            try? await UNUserNotificationCenter.current().add(request)
        }
    }
}
