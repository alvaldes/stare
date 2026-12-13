import AppKit
@preconcurrency import UserNotifications
import StareCore

/// Posts the update notification through the system's notification center,
/// and opens its release page when it is clicked.
///
/// macOS asks the owner for permission the first time a notification is
/// posted, not at launch: a menu bar app that asks for notifications before it
/// has anything to say reads as noise. A refusal is the owner's answer; the
/// Updates card in Settings still names the release.
@MainActor
enum UpdateNotifier {
    /// The notification center needs a real app bundle: `swift run` and the
    /// test runner have none, and the center traps without one.
    static var isAvailable: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
    }

    /// Installs the delegate at launch, so a click on a notification posted
    /// by an earlier run still opens its page. Asks for nothing.
    static func install() {
        guard isAvailable else { return }
        UNUserNotificationCenter.current().delegate = Presenter.shared
    }

    /// Asks for permission when macOS has not asked yet, then posts.
    static func post(_ notification: UpdateNotification) async {
        guard isAvailable else {
            Diag.log("update notification skipped: no app bundle version=\(notification.version.displayString)")
            return
        }
        let center = UNUserNotificationCenter.current()
        center.delegate = Presenter.shared
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound])
            Diag.log("update notification authorization granted=\(granted)")
        } catch {
            Diag.log("update notification authorization failed: \(error)")
        }
        let settings = await center.notificationSettings()
        Diag.log(
            "update notification settings authorization=\(settings.authorizationStatus.rawValue) "
                + "alert=\(settings.alertSetting.rawValue)"
        )

        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.body = notification.body
        content.sound = .default
        content.userInfo = ["url": notification.url.absoluteString]
        let request = UNNotificationRequest(identifier: notification.identifier, content: content, trigger: nil)
        do {
            try await center.add(request)
            Diag.log("update notification posted version=\(notification.version.displayString)")
        } catch {
            Diag.log("update notification failed: \(error)")
        }
    }

    /// Shows the banner while Stare is active too (macOS hides notifications
    /// of the frontmost app by default; Settings being open makes Stare
    /// frontmost) and opens the release page on a click.
    private final class Presenter: NSObject, UNUserNotificationCenterDelegate, Sendable {
        static let shared = Presenter()

        func userNotificationCenter(
            _ center: UNUserNotificationCenter,
            willPresent notification: UNNotification
        ) async -> UNNotificationPresentationOptions {
            [.banner, .sound]
        }

        func userNotificationCenter(
            _ center: UNUserNotificationCenter,
            didReceive response: UNNotificationResponse
        ) async {
            guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
                  let link = response.notification.request.content.userInfo["url"] as? String,
                  let url = URL(string: link) else { return }
            await MainActor.run { _ = NSWorkspace.shared.open(url) }
        }
    }
}
