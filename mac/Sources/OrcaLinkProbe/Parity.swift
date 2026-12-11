import AgentBoardCore
import Foundation
import OrcaLink

/// The phase-2 evidence: the board's snapshot built from the CLI (`environment list`, `repo list`, `worktree ps`
/// per host, exactly as BoardStore.read does) against the same snapshot built from OrcaLink, field by field.
enum Parity {
    static func run(_ o: Options) async throws {
        guard !o.positional.isEmpty else { throw ProbeError.usage("parity needs one or more paired host names") }
        let envs = await EnvMap.load()
        guard let cli = envs.cli else { throw ProbeError.failed("Orca CLI not found") }

        var conns: [(OrcaLinkConnection, CliHost, WorkspaceAddress.Environment)] = []
        for name in o.positional {
            let (c, _) = try await Commands.connect(name)
            let (h, e) = envs.host(for: c.hostStatus?.runtimeId, fallbackName: name)
            conns.append((c, h, e))
        }
        defer { for c in conns { c.0.close() } }
        // This machine's installation id, for parents that live in another store (the CLI reads it the same way).
        let localConn = conns.first { $0.1.env == "local" }?.0
        let installationId = try? await localConn?.call(LinkMethod.lineageList)["installationId"].optString

        let t0 = Date()
        let cliHosts = conns.map(\.1)
        async let cliSnap = cliSnapshot(cli, hosts: cliHosts)
        var linkData: [CliHostData] = []
        for (c, h, e) in conns {
            do { linkData.append(try await LinkRead.hostData(c, host: h, environment: e, localInstallationId: installationId)) }
            catch { linkData.append(CliHostData(host: h, error: String(describing: error))) }
        }
        let linkMs = Int(Date().timeIntervalSince(t0) * 1000)
        let (a, cliMs) = await cliSnap
        let b = snapshotFromCli(linkData)

        let report = compare(cli: a, link: b)
        if o.on("json") {
            Out.json(["hosts": conns.map(\.1.label), "cliMs": cliMs, "linkMs": linkMs, "report": report.json])
            return
        }
        Out.line("hosts: \(conns.map { "\($0.1.label) (env \($0.2.name ?? "-"))" }.joined(separator: ", "))")
        Out.line("read time: CLI \(cliMs) ms, OrcaLink \(linkMs) ms (same moment, in parallel)")
        report.print()
    }

    static func cliSnapshot(_ run: CliRunner, hosts: [CliHost]) async -> (BoardSnapshot, Int) {
        let t0 = Date()
        var data: [CliHostData] = []
        await withTaskGroup(of: (Int, CliHostData).self) { g in
            for (i, h) in hosts.enumerated() {
                g.addTask {
                    let r = await run.run(["repo", "list", "--environment", h.env])
                    let repos = r.json.map { reposFromCli(host: h.label, $0) } ?? []
                    let ps = await run.run(["worktree", "ps", "--limit", "10000", "--environment", h.env])
                    return (i, ps.json != nil ? CliHostData(host: h, ps: ps.json, repos: repos)
                                              : CliHostData(host: h, repos: repos, error: ps.error ?? "no answer"))
                }
            }
            var out: [(Int, CliHostData)] = []
            for await x in g { out.append(x) }
            data = out.sorted { $0.0 < $1.0 }.map(\.1)
        }
        return (snapshotFromCli(data), Int(Date().timeIntervalSince(t0) * 1000))
    }

    // MARK: Comparison

    struct FieldStat { var compared = 0, differ = 0; var examples: [String] = [] }

    struct Report {
        var onlyCli: [String] = [], onlyLink: [String] = []
        var agentsOnlyCli: [String] = [], agentsOnlyLink: [String] = []
        var workspaces = 0, agents = 0
        var fields: [String: FieldStat] = [:]
        var errors: [String] = []
        var projectNameDiffs: [String] = []

        mutating func note(_ field: String, _ id: String, _ a: String, _ b: String) {
            var s = fields[field] ?? FieldStat()
            s.compared += 1
            if a != b {
                s.differ += 1
                if s.examples.count < 3 { s.examples.append("\(id): cli=\(a) link=\(b)") }
            }
            fields[field] = s
        }

        var json: [String: Any] {
            ["workspacesCompared": workspaces, "agentsCompared": agents,
             "workspacesOnlyCli": onlyCli, "workspacesOnlyLink": onlyLink,
             "agentsOnlyCli": agentsOnlyCli, "agentsOnlyLink": agentsOnlyLink,
             "errors": errors, "projectNameDiffs": projectNameDiffs,
             "fields": fields.mapValues { ["compared": $0.compared, "differ": $0.differ, "examples": $0.examples] }]
        }

        func print() {
            Out.line("workspaces compared \(workspaces), agents compared \(agents)")
            Out.line("workspaces only in CLI: \(onlyCli.count)\(onlyCli.isEmpty ? "" : " " + onlyCli.prefix(5).joined(separator: ", "))")
            Out.line("workspaces only in OrcaLink: \(onlyLink.count)\(onlyLink.isEmpty ? "" : " " + onlyLink.prefix(5).joined(separator: ", "))")
            Out.line("agents only in CLI: \(agentsOnlyCli.count)\(agentsOnlyCli.isEmpty ? "" : " " + agentsOnlyCli.prefix(5).joined(separator: ", "))")
            Out.line("agents only in OrcaLink: \(agentsOnlyLink.count)\(agentsOnlyLink.isEmpty ? "" : " " + agentsOnlyLink.prefix(5).joined(separator: ", "))")
            if !errors.isEmpty { Out.line("errors: \(errors.joined(separator: " | "))") }
            if !projectNameDiffs.isEmpty { Out.line("project names differing: \(projectNameDiffs.prefix(5).joined(separator: ", "))") }
            Out.line("field                 compared  differ")
            for (k, s) in fields.sorted(by: { $0.key < $1.key }) {
                Out.line("  \(k.padding(toLength: 20, withPad: " ", startingAt: 0))  \(String(format: "%8d  %6d", s.compared, s.differ))")
                for e in s.examples { Out.line("      \(e)") }
            }
        }
    }

    /// Text fields are compared exactly but shown redacted (first words) in examples.
    static func short(_ s: String?) -> String { s.map { "“\(Redact.firstWords($0, 3))”" } ?? "nil" }

    static func compare(cli a: BoardSnapshot, link b: BoardSnapshot) -> Report {
        var r = Report()
        r.errors = a.errors.map { "cli: \($0)" } + b.errors.map { "link: \($0)" }
        let wa = Dictionary(a.workspaces.map { ($0.id, $0) }, uniquingKeysWith: { x, _ in x })
        let wb = Dictionary(b.workspaces.map { ($0.id, $0) }, uniquingKeysWith: { x, _ in x })
        r.onlyCli = wa.keys.filter { wb[$0] == nil }.sorted()
        r.onlyLink = wb.keys.filter { wa[$0] == nil }.sorted()
        for (k, v) in a.projects where b.projects[k] != nil && b.projects[k] != v { r.projectNameDiffs.append(k) }
        for id in wa.keys.sorted() {
            guard let x = wa[id], let y = wb[id] else { continue }
            r.workspaces += 1
            r.note("ws.env", id, x.env, y.env)
            r.note("ws.selector", id, x.selector ?? "nil", y.selector ?? "nil")
            r.note("ws.environmentId", id, x.environmentId ?? "nil", y.environmentId ?? "nil")
            r.note("ws.project", id, x.project, y.project)
            r.note("ws.repo", id, x.repo, y.repo)
            r.note("ws.name", id, short(x.name), short(y.name))
            r.note("ws.branch", id, x.branch, y.branch)
            r.note("ws.path", id, x.path, y.path)
            r.note("ws.kanban", id, x.kanban ?? "nil", y.kanban ?? "nil")
            r.note("ws.unread", id, "\(x.unread)", "\(y.unread)")
            r.note("ws.pinned", id, "\(x.pinned)", "\(y.pinned)")
            r.note("ws.isMain", id, "\(x.isMain)", "\(y.isMain)")
            r.note("ws.prs", id, x.prs.map(\.url).joined(separator: ","), y.prs.map(\.url).joined(separator: ","))
            r.note("ws.parentId", id, x.parentId ?? "nil", y.parentId ?? "nil")
            r.note("ws.parentMissing", id, "\(x.parentMissing)", "\(y.parentMissing)")
            r.note("ws.bot", id, x.bot ?? "nil", y.bot ?? "nil")
            r.note("ws.workBot", id, x.workBot ?? "nil", y.workBot ?? "nil")
            r.note("ws.lastAt", id, "\(x.lastAt)", "\(y.lastAt)")
            r.note("ws.agentCount", id, "\(x.agents.count)", "\(y.agents.count)")
            let aa = Dictionary(x.agents.map { ($0.id, $0) }, uniquingKeysWith: { p, _ in p })
            let ab = Dictionary(y.agents.map { ($0.id, $0) }, uniquingKeysWith: { p, _ in p })
            r.agentsOnlyCli += aa.keys.filter { ab[$0] == nil }.sorted()
            r.agentsOnlyLink += ab.keys.filter { aa[$0] == nil }.sorted()
            for aid in aa.keys.sorted() {
                guard let p = aa[aid], let q = ab[aid] else { continue }
                r.agents += 1
                r.note("agent.kind", aid, p.kind.rawValue, q.kind.rawValue)
                r.note("agent.agent", aid, p.agent ?? "nil", q.agent ?? "nil")
                r.note("agent.state", aid, p.state.rawValue, q.state.rawValue)
                r.note("agent.outcome", aid, p.outcome ?? "nil", q.outcome ?? "nil")
                r.note("agent.interrupted", aid, "\(p.interrupted)", "\(q.interrupted)")
                r.note("agent.title", aid, short(p.title), short(q.title))
                r.note("agent.prompt", aid, short(p.prompt), short(q.prompt))
                r.note("agent.last", aid, short(p.last), short(q.last))
                r.note("agent.subagents", aid, "\(p.subagents)", "\(q.subagents)")
                r.note("agent.updatedAt", aid, "\(p.updatedAt)", "\(q.updatedAt)")
                r.note("agent.unread", aid, "\(p.unread)", "\(q.unread)")
                r.note("agent.terminal", aid, p.terminal ?? "nil", q.terminal ?? "nil")
                r.note("agent.paneKey", aid, p.paneKey ?? "nil", q.paneKey ?? "nil")
            }
        }
        return r
    }

    /// A snapshot as JSON for `snapshot --json` (it includes chat titles and messages: local use only).
    static func snapshotJSON(_ s: BoardSnapshot) -> [String: Any] {
        ["hosts": s.hosts, "errors": s.errors, "projects": s.projects,
         "workspaces": s.workspaces.map { w -> [String: Any] in
             ["id": w.id, "env": w.env, "selector": w.selector ?? NSNull(), "project": w.project, "repo": w.repo, "name": w.name,
              "branch": w.branch, "kanban": w.kanban ?? NSNull(), "unread": w.unread, "pinned": w.pinned, "isMain": w.isMain,
              "prs": w.prs.map(\.url), "parentId": w.parentId ?? NSNull(), "parentMissing": w.parentMissing,
              "bot": w.bot ?? NSNull(), "workBot": w.workBot ?? NSNull(), "lastAt": w.lastAt,
              "agents": w.agents.map { a -> [String: Any] in
                  ["id": a.id, "kind": a.kind.rawValue, "agent": a.agent ?? NSNull(), "state": a.state.rawValue,
                   "title": a.title ?? NSNull(), "unread": a.unread, "updatedAt": a.updatedAt, "subagents": a.subagents]
              }]
         }]
    }
}
