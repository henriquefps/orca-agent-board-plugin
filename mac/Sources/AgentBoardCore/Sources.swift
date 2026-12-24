import Foundation

// Turns what the Orca CLI answers into a BoardSnapshot (port of `src/sources.ts`, CLI path only).

private let MSG_MAX = 400
private let PROMPT_MAX = 240

private func asState(_ s: String) -> AgentState { AgentState(rawValue: s) ?? .done }

/// `env` is the CLI's `--environment` name; `id` the paired environment's id (nil for this computer).
public struct CliHost: Equatable, Sendable {
    public var env: String, label: String
    public var id: String?
    /// The paired server's SSH target (its endpoint host), for the uncommitted-changes check.
    public var sshHost: String?
    public init(env: String, label: String, id: String? = nil, sshHost: String? = nil) {
        self.env = env; self.label = label; self.id = id; self.sshHost = sshHost
    }
}

/// This computer plus every paired Orca server.
public func hostsFromEnvironments(_ envList: JSON) -> [CliHost] {
    var hosts = [CliHost(env: "local", label: LOCAL_HOST)]
    for e in envList["environments"].array where !isOrcadDeployment(e) {
        let name = e["name"].string
        if !name.isEmpty && name != "local" { hosts.append(CliHost(env: name, label: name, id: e["id"].optString, sshHost: sshHostOf(environment: e))) }
    }
    return hosts
}

/// An environment Orca made for SSH workspaces: a headless runtime (orcad) it deployed over SSH to another machine and
/// reaches through a tunnel (`orcadDeployment`, `connectionDependency: "ssh-tunnel"`). It is not a machine of its own
/// (that machine's Orca, if paired, is listed separately), so the board leaves it out.
public func isOrcadDeployment(_ e: JSON) -> Bool {
    !e["orcadDeployment"].isNull || e["connectionDependency"].string == "ssh-tunnel"
}

/// The saved environments the board leaves out, by name.
public func hiddenEnvironments(_ envList: JSON) -> [String] {
    envList["environments"].array.filter(isOrcadDeployment).map { $0["name"].string }.filter { !$0.isEmpty }
}

public func reposFromCli(host: String, _ repoList: JSON) -> [RepoRow] {
    repoList["repos"].array.map { r in
        RepoRow(host: host, id: r["id"].string, path: r["path"].string, displayName: r["displayName"].optString,
                canonicalKey: r["gitRemoteIdentity"]["canonicalKey"].optString)
    }
}

public func agentFromCli(wsId: String, _ a: JSON, index: Int = 0) -> BoardAgent {
    let paneKey = a["paneKey"].optString
    let kind: AgentKind = (paneKey?.hasPrefix("structured-agent-session") ?? false) ? .chat : .terminal
    let sessionId = a["orcaSessionId"].optString
    let address = a["address"].string
    let updatedAt = a["updatedAt"].int != 0 ? a["updatedAt"].int : a["stateStartedAt"].int
    let main = a["mainAgent"], held = a["state"].string == "working" && main["state"].string == "done"
    return BoardAgent(
        id: "\(wsId)|\(sessionId ?? paneKey ?? "#\(index)")",
        sessionId: sessionId, orcaSessionId: sessionId, paneKey: paneKey,
        terminal: kind == .terminal && address.hasPrefix("term_") ? address : nil,
        kind: kind, agent: a["agentType"].optString, state: asState(a["state"].string),
        outcome: a["mainAgent"]["outcome"].optString, interrupted: a["interrupted"].isTrue,
        title: clip(a["conversationName"].string, 200) ?? clip(a["displayName"].string, 200) ?? clip(a["taskTitle"].string, 200),
        prompt: clip(a["prompt"].string, PROMPT_MAX), last: clip(a["lastAssistantMessage"].string, MSG_MAX),
        background: liveChildKinds(a["children"]),
        updatedAt: updatedAt, turnEndedAt: held ? (main["stateStartedAt"].int != 0 ? main["stateStartedAt"].int : updatedAt) : nil,
        unread: a["activity"]["unread"].isTrue)
}

/// The kinds of an agent's live child work (`children`, Orca's `AgentChildWorkView`s), as Orca's background-task roster
/// counts them: the views that have not settled, without those a live one owns (Orca nests them under it).
func liveChildKinds(_ children: JSON) -> [String] {
    let views = children.array
    let live = Set(views.filter { $0["membership"].string != "settled" }.map { $0["id"].string }.filter { !$0.isEmpty })
    return views.filter { v in
        let owner = v["parentChildWorkId"].string
        return v["membership"].string != "settled" && (owner.isEmpty || !live.contains(owner))
    }.map { v in ["agent", "command", "monitor", "workflow"].contains(v["kind"].string) ? v["kind"].string : "unknown" }
}

public struct CliHostData {
    public var host: CliHost
    public var ps: JSON?
    public var repos: [RepoRow]
    public var error: String?
    /// This is the host's last good answer, shown while it is away (since this ms).
    public var staleSince: Int64?
    /// The host's bots (`bots.list` over OrcaLink): Home Chat and picture. Nil through the CLI, which does not say.
    public var bots: [BotInfo]?
    /// The groups this host's Orca files bots in (its own and other computers').
    public var botGroups: [BotGroup] = []
    /// Forked chats: session id → the session it was forked from (OrcaLink's chat status). Empty through the CLI.
    public var forks: [String: String] = [:]
    public init(host: CliHost, ps: JSON? = nil, repos: [RepoRow] = [], error: String? = nil, staleSince: Int64? = nil,
                bots: [BotInfo]? = nil, forks: [String: String] = [:]) {
        self.host = host; self.ps = ps; self.repos = repos; self.error = error; self.staleSince = staleSince
        self.bots = bots; self.forks = forks
    }
}

// MARK: Bots

/// One bot from `bots.list`: `{id, name, folderWorkspaceId, avatar, chatSessionId, …}`. `avatar` is
/// `mascot:<id>` (with its tile's `avatarColor` and its `avatarOutfit`, both optional), `upload:<version>` (a picture
/// read with `bots.avatar.read {botId}`), an emoji, or null;
/// `chatSessionId` is the bot's Home Chat (one per bot; a new home replaces it).
public struct BotInfo: Equatable, Sendable {
    public var id: String
    public var name: String
    public var folderWorkspaceId: String
    public var avatar: String?
    public var avatarColor: String?
    public var avatarOutfit: String?
    public var homeSessionId: String?
    /// The uploaded picture's PNG, once read (`bots.avatar.read`).
    public var png: Data?
    public var paused = false
    public init(id: String, name: String, folderWorkspaceId: String = "", avatar: String? = nil, avatarColor: String? = nil, avatarOutfit: String? = nil,
                homeSessionId: String? = nil, png: Data? = nil) {
        self.avatarColor = avatarColor; self.avatarOutfit = avatarOutfit
        self.id = id; self.name = name; self.folderWorkspaceId = folderWorkspaceId; self.avatar = avatar
        self.homeSessionId = homeSessionId; self.png = png
    }
    /// The picture needs `bots.avatar.read`: `avatar` is `upload:<version>`.
    public var uploadVersion: String? {
        guard let a = avatar, a.hasPrefix("upload:") else { return nil }
        let v = String(a.dropFirst("upload:".count))
        return v.isEmpty ? nil : v
    }
    /// What the board draws: the uploaded picture once read, the mascot, the emoji, else the initial (also for a mascot
    /// we have no picture of).
    public func boardAvatar(host: String) -> BotAvatar {
        if let v = uploadVersion, let png, !png.isEmpty { return .image(key: "\(host)|\(id)|\(v)", png: png) }
        guard let a = avatar?.trimmingCharacters(in: .whitespaces), !a.isEmpty, !a.hasPrefix("upload:") else { return .initial }
        if a.hasPrefix("mascot:") {
            let mascot = String(a.dropFirst("mascot:".count))
            guard MASCOT_IDS.contains(mascot) else { return .initial }
            let color = avatarColor.flatMap { $0.range(of: "^#[0-9a-f]{6}$", options: .regularExpression) == nil ? nil : $0 }
            return .mascot(id: mascot, color: color ?? MASCOT_COLOR, outfit: avatarOutfit)
        }
        return a.count <= 4 ? .emoji(a) : .initial
    }
}

/// A stable pick among `count` colours for a bot's initial circle (FNV-1a of the name, so it never changes between
/// launches, unlike Swift's `hashValue`).
public func avatarColorIndex(_ name: String, count: Int) -> Int {
    guard count > 0 else { return 0 }
    var h: UInt32 = 2_166_136_261
    for b in name.utf8 { h = (h ^ UInt32(b)) &* 16_777_619 }
    return Int(h % UInt32(count))
}

/// The letter of a bot's initial circle.
public func botInitial(_ name: String) -> String {
    name.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "?"
}

/// `bots.list`'s answer (tolerant: a bot without an id or a name is skipped). An empty list when bots are off.
public func botsFromList(_ j: JSON) -> [BotInfo] {
    if j["botsEnabled"].raw as? Bool == false { return [] }
    return j["bots"].array.compactMap { b in
        guard let id = b["id"].optString, let name = b["name"].optString else { return nil }
        var info = BotInfo(id: id, name: name, folderWorkspaceId: b["folderWorkspaceId"].string, avatar: b["avatar"].optString,
                           avatarColor: b["avatarColor"].optString, avatarOutfit: b["avatarOutfit"].optString, homeSessionId: b["chatSessionId"].optString)
        info.paused = b["paused"].isTrue
        return info
    }
}

/// A group of bots as a person arranged them in one computer's Orca.
public struct BotGroup: Equatable, Sendable {
    public var id: String
    public var name: String
    public var botIds: [String]
    public init(id: String, name: String, botIds: [String]) { self.id = id; self.name = name; self.botIds = botIds }
}

/// `bots.list`'s `botSidebarFolders`: `{folders: [{id, name, keys: ["<computer>/<bot id>"]}]}`. Each Orca names the
/// other computers its own way, so only the bot's id, unique everywhere, is kept. None from an older Orca.
public func botGroupsFromList(_ j: JSON) -> [BotGroup] {
    j["botSidebarFolders"]["folders"].array.compactMap { f in
        guard let id = f["id"].optString, let name = f["name"].optString else { return nil }
        return BotGroup(id: id, name: name, botIds: f["keys"].array.compactMap { $0.string.split(separator: "/").last.map(String.init) })
    }
}

/// Files each bot as Orca mobile does: in its own computer's group, else in the only other computer's that has it; two
/// others that disagree leave it out.
func fileBots(_ snap: inout BoardSnapshot, _ data: [CliHostData]) {
    var own: [String: String] = [:], others: [String: Set<String>] = [:]
    let hostOf = Dictionary(snap.workspaces.compactMap { w in w.botId.map { ($0, w.host) } }, uniquingKeysWith: { a, _ in a })
    for d in data {
        for g in d.botGroups {
            let id = "\(d.host.label)|\(g.id)"
            snap.botGroups.append(BotGroup(id: id, name: g.name, botIds: g.botIds))
            for b in g.botIds { if hostOf[b] == d.host.label { own[b] = id } else { others[b, default: []].insert(id) } }
        }
    }
    for i in snap.workspaces.indices {
        guard let b = snap.workspaces[i].botId else { continue }
        snap.workspaces[i].botGroup = own[b] ?? (others[b]?.count == 1 ? others[b]?.first : nil)
    }
}

/// The bot a home workspace belongs to: by its folder workspace (`folder:<id>` in `worktree.ps`), else by name.
public func botInfo(for worktreeId: String, name: String, in bots: [BotInfo]) -> BotInfo? {
    bots.first { !$0.folderWorkspaceId.isEmpty && ($0.folderWorkspaceId == worktreeId || "folder:" + $0.folderWorkspaceId == worktreeId) }
        ?? bots.first { $0.name == name }
}

private struct ParentLink { var host: String?; var keys: [String] }

/// Builds the snapshot from every host's `worktree ps` and `repo list`. A project is a Git remote
/// (`canonicalKey`); repositories without one stay per host. Bots' home workspaces (`botHome`) form one project,
/// `BOTS_PROJECT`, on every host, and their cards take each chat's own title (`botChatTitle`).
public func snapshotFromCli(_ data: [CliHostData], extra: [BoardWorkspace] = []) -> BoardSnapshot {
    let repos = data.flatMap(\.repos)
    var projectOf: [String: String] = [:]
    for r in repos { projectOf["\(r.host)|\(r.id)"] = projectKeyOf(r) }
    var names = projectNames(repos)
    var labelOfEnv: [String: String] = [:]
    for d in data { labelOfEnv[d.host.env] = d.host.label }
    var errors: [String] = []
    var workspaces: [BoardWorkspace] = []
    var parents: [String: ParentLink] = [:]
    var index: [String: String] = [:]

    for d in data {
        let h = d.host
        guard let ps = d.ps, d.error == nil else {
            errors.append("\(h.label): \(d.error ?? L("no answer"))")
            continue
        }
        for w in ps["worktrees"].array {
            let worktreeId = w["worktreeId"].string
            if worktreeId.isEmpty { continue }
            let id = "\(h.label)|\(worktreeId)"
            let repo = w["repo"].string
            let bot = botNameOf(w)
            let project = bot != nil ? BOTS_PROJECT : (projectOf["\(h.label)|\(w["repoId"].string)"] ?? "\(h.label):\(repo)")
            if names[project] == nil { names[project] = bot != nil ? (repo.isEmpty ? BOTS_NAME : repo) : repo }
            let address = w["address"]
            let info = bot.flatMap { b in d.bots.flatMap { botInfo(for: worktreeId, name: b, in: $0) } }
            let agents = w["agents"].array.enumerated()
                .map { e -> BoardAgent in
                    var a = agentFromCli(wsId: id, e.element, index: e.offset)
                    a.forkedFrom = a.orcaSessionId.flatMap { d.forks[$0] }
                    if bot != nil {
                        let activityTitle = e.element["activity"]["title"].raw as? String
                        a.title = botChatTitle(activityTitle: activityTitle, fallback: a.title).flatMap { clip($0, 200) }
                        a.home = isHomeChat(a, activityTitle: activityTitle, info: info)
                    }
                    return a
                }
                .sorted { $0.updatedAt > $1.updatedAt }
            let identityKey = w["identity"]["key"].string
            let branch = w["branch"].string
            let prs = prsOf(w, remote: bot == nil ? project : nil)
            workspaces.append(BoardWorkspace(
                id: id, host: h.label, env: address["environment"].optString ?? h.env, worktreeId: worktreeId,
                environmentId: h.id, selector: address["worktree"].optString ?? "id:\(worktreeId)",
                project: project, repo: repo,
                name: w["displayName"].optString ?? repo,
                branch: branch.hasPrefix("refs/heads/") ? String(branch.dropFirst("refs/heads/".count)) : branch,
                path: w["path"].string, kanban: w["workspaceStatus"].optString,
                unread: w["unread"].isTrue, pinned: w["isPinned"].isTrue, isMain: w["isMainWorktree"].isTrue,
                prs: prs, lastAt: max(w["lastActivityAt"].int, agents.map(\.updatedAt).max() ?? 0), bot: bot,
                workBot: bot == nil ? w["bot"].optString : nil, sshHost: h.sshHost, agents: agents,
                staleSince: d.staleSince))
            if let info {
                workspaces[workspaces.count - 1].avatar = info.boardAvatar(host: h.label); workspaces[workspaces.count - 1].botId = info.id
                workspaces[workspaces.count - 1].botPaused = info.paused
            }
            let p = w["parent"]
            if !p.isNull {
                var envName = p["environment"]["name"].string
                if envName.isEmpty { envName = p["environment"].string }
                let keys = [p["selector"].string, p["address"]["worktree"].string].filter { !$0.isEmpty }
                let hostName: String? = envName.isEmpty ? nil : (labelOfEnv[envName] ?? (envName == "local" ? LOCAL_HOST : envName))
                parents[id] = ParentLink(host: hostName, keys: keys)
            } else if let pw = w["parentWorktreeId"].optString {
                parents[id] = ParentLink(host: h.label, keys: [pw])
            }
            var ks = [worktreeId, "id:\(worktreeId)"]
            if !identityKey.isEmpty { ks += [identityKey, "identity:\(identityKey)"] }
            for k in ks { index["\(h.label)|\(k)"] = id }
        }
    }

    for i in workspaces.indices {
        guard let ref = parents[workspaces[i].id] else { continue }
        let hostsToTry = ref.host.map { [$0] } ?? ([workspaces[i].host] + data.map(\.host.label))
        outer: for host in hostsToTry {
            for k in ref.keys {
                if let hit = index["\(host)|\(k)"], hit != workspaces[i].id {
                    workspaces[i].parentId = hit
                    break outer
                }
            }
        }
        workspaces[i].parentMissing = workspaces[i].parentId == nil
    }

    for f in extra {
        workspaces.append(f)
        names[f.project] = L("Floating workspace")
    }
    var snap = BoardSnapshot()
    snap.hosts = data.map(\.host.label)
    snap.projects = names
    for r in repos where projectKeyOf(r) != folderKeyOf(r) { snap.movedKeys[folderKeyOf(r)] = projectKeyOf(r) }
    snap.workspaces = workspaces
    snap.errors = errors
    fileBots(&snap, data)
    return snap
}

/// A bot chat is its bot's Home Chat: the session `bots.list` names (`chatSessionId`) when the host listed the bot
/// (none when it names none), else (the CLI) the chat Orca's sidebar titles "Home" (`activity.title`, empty on a
/// new home).
public func isHomeChat(_ a: BoardAgent, activityTitle: String?, info: BotInfo?) -> Bool {
    if let info {
        guard let home = info.homeSessionId, let s = a.orcaSessionId else { return false }
        return home == s
    }
    guard let t = activityTitle?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
    return t.isEmpty || t == "Home"
}

/// A workspace's pull requests: the PR Orca linked to it (`linkedPR`) and the ones its agents mentioned
/// (`linkedItems` of type `pr`), once each by URL, in that order. A PR linked by number only (Orca has not
/// looked it up yet) gets its URL from the repository's remote (`remote`, a `github.com/<owner>/<name>` key).
public func prsOf(_ w: JSON, remote: String? = nil) -> [BoardPr] {
    var out: [BoardPr] = []
    let lp = w["linkedPR"]
    let items = (lp.isNull ? [] : [lp]) + w["linkedItems"].array.filter { $0["type"].string == "pr" }
    for p in items {
        let n = Int(p["number"].int)
        var url = p["url"].string
        if url.isEmpty, let r = remote, r.lowercased().hasPrefix("github.com/"), r.split(separator: "/").count == 3 {
            url = "https://\(r)/pull/\(n)"
        }
        if url.isEmpty || n <= 0 || out.contains(where: { $0.url == url }) { continue }
        out.append(BoardPr(number: n, url: url))
    }
    return out
}

public let FLOATING_WORKSPACE_ID = "global-floating-terminal"

/// The floating workspace's chats, from `agent show <id>` answers (newest first).
public func floatingWorkspace(_ shows: [JSON]) -> BoardWorkspace? {
    let id = "\(LOCAL_HOST)|\(FLOATING_WORKSPACE_ID)"
    var agents: [BoardAgent] = []
    for r in shows {
        let p = r["places"].array.first ?? JSON(nil)
        if p["paneKey"].string.isEmpty && p["title"].string.isEmpty { continue }
        let sessionId = r["orcaSessionId"].optString ?? p["orcaSessionId"].optString
        agents.append(BoardAgent(
            id: "\(id)|\(sessionId ?? p["paneKey"].string)", sessionId: sessionId, orcaSessionId: sessionId,
            paneKey: p["paneKey"].optString, kind: .chat, agent: p["agent"].optString, state: asState(p["state"].string),
            title: clip(p["title"].string, 200), last: clip(p["lastAssistantMessage"].string, MSG_MAX),
            updatedAt: p["updatedAt"].int))
    }
    if agents.isEmpty { return nil }
    agents.sort { $0.updatedAt > $1.updatedAt }
    return BoardWorkspace(id: id, host: LOCAL_HOST, env: "local", worktreeId: FLOATING_WORKSPACE_ID, selector: nil,
                          project: "\(LOCAL_HOST):floating", repo: "Floating", name: "floating workspace", floating: true,
                          lastAt: agents[0].updatedAt, agents: agents)
}
