import AgentBoardCore
import Foundation

// `chat.targets`: the chats the Android app can put a share in (docs/phone.md, "Sharing into a chat"): every one that
// opens on the phone and takes messages (not a group's member), on every machine, whatever the board filters.

struct ChatTargetVM: Encodable { var id: String; var title: String; var place: String; var machine: String; var status: String; var time: String; var avatar: AvatarVM?
    /// Who speaks in it, as `ChatHeader.about`.
    var about: [String: String] }

extension ChatHub {
    /// `{chats, loaded}`, the newest first; `loaded` false while the board has not been read once (the list may lack some).
    func targets() -> WireValue {
        let i = engine.inputs, snap = i.snapshot
        let found = snap.workspaces.filter { $0.staleSince == nil }.flatMap { w in
            w.agents.filter { canReply($0) && engine.phoneChat(($0, w)) }.map { ($0, w) }
        }
        let chats = found.sorted { $0.0.updatedAt > $1.0.updatedAt }.map { a, w in
            ChatTargetVM(id: a.id, title: i.pendingTitles[a.id]?.title ?? a.title ?? a.prompt ?? L("(untitled)"),
                         place: w.bot ?? (w.floating ? L("Floating workspace") : "\(ViewModels.projectName(snap, w)) / \(w.name)"), machine: w.host,
                         status: cardStatus(a, w).status.rawValue, time: ago(a.updatedAt, now: i.now), avatar: w.isBot ? ViewModels.avatar(w, i) : nil,
                         about: AndroidCenter.about(a.id, i).compactMapValues { $0 as? String })
        }
        return .object(["chats": wire(chats), "loaded": .bool(i.loaded)])
    }
}
