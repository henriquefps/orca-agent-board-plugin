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
    for e in envList["environments"].array {
        let name = e["name"].string
        if !name.isEmpty && name != "local" { hosts.append(CliHost(env: name, label: name, id: e["id"].optString, sshHost: sshHostOf(environment: e))) }
    }
    return hosts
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
    return BoardAgent(
        id: "\(wsId)|\(sessionId ?? paneKey ?? "#\(index)")",
        sessionId: sessionId, orcaSessionId: sessionId, paneKey: paneKey,
        terminal: kind == .terminal && address.hasPrefix("term_") ? address : nil,
        kind: kind, agent: a["agentType"].optString, state: asState(a["state"].string),
        outcome: a["mainAgent"]["outcome"].optString, interrupted: a["interrupted"].isTrue,
        title: clip(a["conversationName"].string, 200) ?? clip(a["displayName"].string, 200) ?? clip(a["taskTitle"].string, 200),
        prompt: clip(a["prompt"].string, PROMPT_MAX), last: clip(a["lastAssistantMessage"].string, MSG_MAX),
        subagents: a["children"].array.count,
        updatedAt: a["updatedAt"].int != 0 ? a["updatedAt"].int : a["stateStartedAt"].int,
        unread: a["activity"]["unread"].isTrue)
}

public struct CliHostData {
    public var host: CliHost
    public var ps: JSON?
    public var repos: [RepoRow]
    public var error: String?
    /// This is the host's last good answer, shown while it is away (since this ms).
    public var staleSince: Int64?
    public init(host: CliHost, ps: JSON? = nil, repos: [RepoRow] = [], error: String? = nil, staleSince: Int64? = nil) {
        self.host = host; self.ps = ps; self.repos = repos; self.error = error; self.staleSince = staleSince
    }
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
            let agents = w["agents"].array.enumerated()
                .map { e -> BoardAgent in
                    var a = agentFromCli(wsId: id, e.element, index: e.offset)
                    if bot != nil { a.title = botChatTitle(activityTitle: e.element["activity"]["title"].raw as? String, fallback: a.title).flatMap { clip($0, 200) } }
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
    snap.workspaces = workspaces
    snap.errors = errors
    return snap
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
