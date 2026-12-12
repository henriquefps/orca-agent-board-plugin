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
    private var known: Set<String>?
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
        let keys = needsYouKeys(snap, store.fam)
        let fresh = newlyNeedingYou(before: known, now: keys)
        known = Set(keys)
        guard Prefs.shared.notifyNeedsYou, !fresh.isEmpty, let c = center else { return }
        let content = UNMutableNotificationContent()
        if fresh.count == 1, let (a, w) = agent(fresh[0], snap) {
            let project = w.floating ? L("Floating workspace") : snap.projects[w.project].flatMap { $0.isEmpty ? nil : $0 } ?? w.repo
            content.title = a.title ?? a.prompt ?? L("(untitled)")
            content.subtitle = (w.floating ? project : "\(project) / \(w.name)") + " · \(w.host)"
            content.body = cardStatus(a, w).label
        } else {
            content.title = L(fresh.count == 1 ? "%d needs you" : "%d need you", fresh.count)
        }
        content.userInfo = ["switcherKey": fresh[0]]
        content.sound = .default
        c.add(UNNotificationRequest(identifier: fresh[0], content: content, trigger: nil))
    }

    private func agent(_ key: String, _ snap: BoardSnapshot) -> (BoardAgent, BoardWorkspace)? {
        for w in snap.workspaces { for a in w.agents where recentKey(agent: a.id) == key { return (a, w) } }
        return nil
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
