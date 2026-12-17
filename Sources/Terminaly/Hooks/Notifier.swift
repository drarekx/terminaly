import AppKit
import UserNotifications

@MainActor
enum Notifier {
    /// UNUserNotificationCenter needs a real app bundle; `swift run` binaries have none.
    static var available: Bool { Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app") }

    static let permissionCategory = "PERMISSION"
    static let allowAction = "ALLOW"
    static let denyAction = "DENY"

    static func requestAuthorization() {
        guard available else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        let allow = UNNotificationAction(identifier: allowAction, title: String(localized: "Allow"), options: [])
        let deny = UNNotificationAction(identifier: denyAction, title: String(localized: "Deny"), options: [.destructive])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: permissionCategory, actions: [allow, deny], intentIdentifiers: []),
        ])
    }

    static func clear(sessionID: UUID) {
        guard available else { return }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [sessionID.uuidString])
    }

    static func post(session: Session, project: Project?, status: SessionStatus, detail: String?, permission: Bool = false) {
        guard available, UserDefaults.standard.object(forKey: "notificationsEnabled") as? Bool ?? true else { return }
        let content = UNMutableNotificationContent()
        content.title = session.title + (project.map { " · \($0.name)" } ?? "")
        content.body = detail ?? (status == .needsInput ? String(localized: "Needs your input") : String(localized: "Finished"))
        content.sound = .default
        content.userInfo = ["sessionID": session.id.uuidString]
        if permission { content.categoryIdentifier = permissionCategory }
        let req = UNNotificationRequest(identifier: session.id.uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    /// Not about a session: `info` says what to open.
    static func post(title: String, body: String, id: String, info: [String: String]) {
        guard available, UserDefaults.standard.object(forKey: "notificationsEnabled") as? Bool ?? true else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = info
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    static func updateBadge(count: Int) {
        NSApp.dockTile.badgeLabel = count > 0 ? String(count) : nil
    }
}
