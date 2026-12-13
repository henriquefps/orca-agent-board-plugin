import AppKit
import Combine
import UserNotifications
import AgentBoardCore

/// Settings, Quick switcher, Notify when an agent needs you (off by default): a macOS notification when an agent
/// starts needing you; clicking it opens the quick switcher on that agent.
@MainActor
final class NeedsYouNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NeedsYouNotifier()
    private var bag = Set<AnyCancellable>()
    private var watch = NeedsYouWatch()
    /// Only inside the app bundle: `UNUserNotificationCenter` needs one (not `swift run`).
    private var center: UNUserNotificationCenter? { Bundle.main.bundleIdentifier == nil ? nil : .current() }

    func start() {
        center?.delegate = self
        BoardStore.shared.$snapshot.receive(on: RunLoop.main).sink { [weak self] s in self?.update(s) }.store(in: &bag)
    }

    /// Turning the setting on asks macOS for permission; refused, the setting goes back off.
    func requestPermission() {
        guard let c = center else { return }
        c.requestAuthorization(options: [.alert, .sound]) { ok, _ in
            if !ok { Task { @MainActor in Prefs.shared.notifyNeedsYou = false } }
        }
    }

    private func update(_ snap: BoardSnapshot) {
        let store = BoardStore.shared
        guard store.loaded, !BoardStore.demo else { return }
        let fresh = watch.update(snap, store.fam)
        guard Prefs.shared.notifyNeedsYou, let note = needsYouNote(fresh, snap), let c = center else { return }
        let content = UNMutableNotificationContent()
        content.title = note.title
        if let s = note.subtitle { content.subtitle = s }
        if let b = note.body { content.body = b }
        content.userInfo = ["switcherKey": note.key]
        content.sound = .default
        c.add(UNNotificationRequest(identifier: note.key, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let key = response.notification.request.content.userInfo["switcherKey"] as? String
        await MainActor.run {
            let s = SwitcherController.shared
            s.show(needsYou: true)
            if let key, s.entries.contains(where: { $0.id == key }) { s.selected = key }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
