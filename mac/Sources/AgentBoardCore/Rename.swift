import Foundation

// Renaming a chat from its card (0.10.0): the request sent over OrcaLink, built here so it can be tested. Pure.

public enum ChatRename {
    /// `agentSession.rename {sessionId, name}` → `{name, applied}`. `name` is 1…4096 characters (strict params).
    public static let method = "agentSession.rename"
    /// The host lets paired devices rename chats; Orca's phone client offers Rename only when it is advertised.
    public static let capability = "agent-session.rename.phone.v1"
    /// Orca keeps chat names to 200 characters (longer ones are cut where it shows them).
    public static let maxLength = 200
}

/// What the board sends for a new title. There is no way back to Orca's automatic name: `name` must not be empty,
/// and `agentSession.regenerateName` keeps a name the person set, so an empty title is refused, as in Orca's phone client.
public struct RenameRequest: Equatable, Sendable {
    public var method: String
    public var params: [String: String]
    /// The title the card shows until the board's read has it.
    public var optimisticTitle: String
}

/// A chat name as Orca stores it: control characters and line breaks become single spaces, the ends are trimmed,
/// and it is cut to 200 characters.
public func normalizedChatName(_ s: String) -> String {
    var out = ""
    var space = false
    for u in s.unicodeScalars {
        let blank = CharacterSet.whitespacesAndNewlines.contains(u) || CharacterSet.controlCharacters.contains(u)
        if blank { space = !out.isEmpty; continue }
        if space { out.unicodeScalars.append(" "); space = false }
        out.unicodeScalars.append(u)
    }
    return out.count > ChatRename.maxLength ? String(out.prefix(ChatRename.maxLength)).trimmingCharacters(in: .whitespaces) : out
}

/// The request for renaming `sessionId` to `title`; nil when there is no session id, the title is empty, or nothing changes.
public func renameRequest(sessionId: String?, title: String, current: String?) -> RenameRequest? {
    guard let sid = sessionId?.trimmingCharacters(in: .whitespaces), !sid.isEmpty else { return nil }
    let id = sid.hasPrefix(ORCA_SESSION_PREFIX) ? String(sid.dropFirst(ORCA_SESSION_PREFIX.count)) : sid
    let name = normalizedChatName(title)
    if name.isEmpty || name == current { return nil }
    return RenameRequest(method: ChatRename.method, params: ["sessionId": id, "name": name], optimisticTitle: name)
}

/// Whether the card can offer Rename, and why not.
public enum RenameAvailability: Equatable, Sendable {
    case available
    /// A terminal agent, or a chat without an Orca session id.
    case notAChat
    /// The host is read through the CLI: renaming needs its OrcaLink pairing.
    case needsPairing
    /// The host is connected but does not advertise renaming for paired devices.
    case unsupported
}

/// `linked`: the host is read over OrcaLink now; `capable`: it advertises `ChatRename.capability`.
public func renameAvailability(_ a: BoardAgent, _ w: BoardWorkspace, linked: Bool, capable: Bool) -> RenameAvailability {
    guard a.kind == .chat, orcaSessionRef(a) != nil else { return .notAChat }
    if !linked { return .needsPairing }
    return capable ? .available : .unsupported
}
