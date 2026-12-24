import Foundation

// Profiles: a name and a set of projects (and bots) the board shows, before the pills. "All" (no profile) is the
// board as it always was. The quick switcher and the menu bar count ignore profiles.

/// A saved profile. `members` holds project keys (the key the Projects view groups by, the same on every host) and
/// bot keys (`profileBotKey`), so a project or a bot is in a profile wherever it runs.
public struct BoardProfile: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var members: [String]
    public init(id: String = UUID().uuidString, name: String, members: [String] = []) {
        self.id = id; self.name = name; self.members = members
    }
}

/// A bot's member key: `bot:<name>`, the same on every host.
public func profileBotKey(_ name: String) -> String { "bot:" + name }

/// What a workspace counts as in a profile: its bot for a bot's home workspace, else its project.
public func profileMemberKey(_ w: BoardWorkspace) -> String {
    if w.project == BOTS_PROJECT, let b = w.bot { return profileBotKey(b) }
    return w.project
}

/// The active id of the picker's "No profile": what `unfiled` lists. Not a saved profile.
public let NO_PROFILE = "no-profile"

/// The project or bot is in no profile while there is at least one. With none saved nothing is out of place.
public func inNoProfile(_ key: String, _ profiles: [BoardProfile]) -> Bool {
    !profiles.isEmpty && !profiles.contains { $0.members.contains(key) }
}

/// The projects and bots on the board that are in no profile: what "No profile" counts and shows.
public func unfiled(_ snap: BoardSnapshot, _ profiles: [BoardProfile]) -> [ProfileCandidate] {
    profileCandidates(snap, []).filter { inNoProfile($0.key, profiles) }
}

/// The profiles with the keys of folders that gained a Git remote (`BoardSnapshot.movedKeys`) replaced by the remote,
/// so a project stays in its profiles.
public func followRemotes(_ profiles: [BoardProfile], _ snap: BoardSnapshot) -> [BoardProfile] {
    profiles.map { p in
        guard p.members.contains(where: { snap.movedKeys[$0] != nil }) else { return p }
        var p = p, seen: Set<String> = []
        p.members = p.members.map { snap.movedKeys[$0] ?? $0 }.filter { seen.insert($0).inserted }
        return p
    }
}

/// The members of the active profile, or nil for "All" (also when the active id is unknown: a deleted profile).
/// "No profile" needs the board (`snap`) to know what is in none.
public func profileScope(_ profiles: [BoardProfile], active: String, in snap: BoardSnapshot? = nil) -> Set<String>? {
    if active == NO_PROFILE, let snap, !profiles.isEmpty { return Set(unfiled(snap, profiles).map(\.key)) }
    guard !active.isEmpty, let p = profiles.first(where: { $0.id == active }) else { return nil }
    return Set(p.members)
}

/// Whether a member key passes the active profile, for what outlives the board (an Inbox row, a task, a notification);
/// nil for All. "No profile" passes any key that is in none, on the board or not.
public func profileFilter(_ profiles: [BoardProfile], active: String) -> ((String) -> Bool)? {
    if active == NO_PROFILE, !profiles.isEmpty { return { inNoProfile($0, profiles) } }
    return profileScope(profiles, active: active).map { scope in { scope.contains($0) } }
}

/// The member keys a view shows: under "No profile" the rest of `unfiled` is listed after them.
public func shownMembers(_ view: ViewName, _ c: BoardContent, _ r: RunsContent) -> Set<String> {
    let ws = switch view {
    case .runs: r.groups.flatMap { g in [g.coordinator?.ws].compactMap { $0 } + g.items.compactMap(\.ws) }
    case .list: c.list.map(\.ws.ws) + (c.pinned?.nodes.map(\.ws.ws) ?? [])
    case .projects, .tree: c.visible.map(\.ws)
    }
    return Set(ws.map(profileMemberKey))
}

public func inProfile(_ scope: Set<String>?, _ w: BoardWorkspace) -> Bool {
    guard let scope else { return true }
    return scope.contains(profileMemberKey(w))
}

/// Adds or removes one member.
public func toggleMember(_ p: BoardProfile, _ key: String) -> BoardProfile {
    var p = p
    if let i = p.members.firstIndex(of: key) { p.members.remove(at: i) } else { p.members.append(key) }
    return p
}

/// The saved profiles: none before 0.10.2 (no key), and none when the data cannot be read.
public func decodeProfiles(_ data: Data?) -> [BoardProfile] {
    guard let data, let ps = try? JSONDecoder().decode([BoardProfile].self, from: data) else { return [] }
    return ps
}

/// One line of the Profiles screen's checklist.
public struct ProfileCandidate: Identifiable, Equatable, Sendable {
    public enum Kind: Sendable { case project, bot }
    public var key: String
    public var name: String
    public var kind: Kind
    /// On the board now. A saved key not seen now still lists (muted), so it is not lost.
    public var seen: Bool
    public var id: String { key }
}

/// Every project and bot a profile can hold: those on the board now (projects by name, then bots by name), then the
/// keys saved in any profile but not seen now.
public func profileCandidates(_ snap: BoardSnapshot, _ profiles: [BoardProfile]) -> [ProfileCandidate] {
    var projects: [String: String] = [:], bots: [String: String] = [:], hosts: [String: [String]] = [:]
    for w in snap.workspaces {
        let key = profileMemberKey(w)
        if !(hosts[key]?.contains(w.host) ?? false) { hosts[key, default: []].append(w.host) }
        if w.project == BOTS_PROJECT {
            if let b = w.bot { bots[key] = b }
        } else if projects[key] == nil {
            projects[key] = snap.projects[w.project].flatMap { $0.isEmpty ? nil : $0 } ?? (w.repo.isEmpty ? key : w.repo)
        }
    }
    // Two projects with one name (a folder with no Git remote on two machines): each says where it is.
    let names = Array(projects.values)
    for (k, n) in projects where names.filter({ $0 == n }).count > 1 { projects[k] = n + " · " + (hosts[k] ?? []).joined(separator: ", ") }
    func sorted(_ d: [String: String], _ kind: ProfileCandidate.Kind) -> [ProfileCandidate] {
        d.map { ProfileCandidate(key: $0.key, name: $0.value, kind: kind, seen: true) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
    var out = sorted(projects, .project) + sorted(bots, .bot)
    var have = Set(out.map(\.key))
    for p in profiles { for k in p.members where !have.contains(k) {
        have.insert(k)
        let bot = k.hasPrefix("bot:")
        out.append(ProfileCandidate(key: k, name: bot ? String(k.dropFirst(4)) : savedProjectName(k), kind: bot ? .bot : .project, seen: false))
    } }
    return out
}

/// A name for a saved project key that is not on the board: the end of its remote (`acme/web-shop`) or its folder.
func savedProjectName(_ key: String) -> String {
    let parts = key.split(separator: "/")
    if parts.count >= 3 { return parts.suffix(2).joined(separator: "/") }
    return folderOf(key)
}

// MARK: Machines chip

/// The header's machines chip: `● 4` green when every machine is online, `● 3/4` amber when one is offline (amber `● 4`
/// when one is only slow or reconnecting), red when one fails (authentication or an error), or the picked machine's
/// name with its dot.
public struct MachinesChip: Equatable, Sendable {
    public enum Tone: Sendable { case ok, warning, error, unknown }
    public var text: String
    public var tone: Tone
    public var picked: Bool
}

public func machinesChip(_ health: [HostHealth], picked: String) -> MachinesChip {
    func tone(_ h: HostHealth) -> MachinesChip.Tone {
        switch h.state {
        case .online: .ok
        case .unknown: .unknown
        case .degraded: h.lastFetchFailed || h.problem == .auth ? .error : .warning
        case .offline: h.problem == .auth ? .error : .warning
        }
    }
    if !picked.isEmpty {
        let h = health.first { $0.host == picked }
        return MachinesChip(text: picked, tone: h.map(tone) ?? .unknown, picked: true)
    }
    let tones = health.map(tone)
    let up = health.filter { $0.state != .offline }.count
    let calm = tones.allSatisfy { $0 == .ok || $0 == .unknown }
    let t: MachinesChip.Tone = tones.contains(.error) ? .error : calm ? (tones.contains(.ok) ? .ok : .unknown) : .warning
    return MachinesChip(text: up == health.count ? "\(health.count)" : "\(up)/\(health.count)", tone: t, picked: false)
}
