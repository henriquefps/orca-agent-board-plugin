import AgentBoardCore
import AgentBoardLink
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
            let target = LinkTarget(key: e.id ?? h.label, host: h, environment: e)
            do { linkData.append(try await LinkRead.hostData(c, target: target, localInstallationId: installationId)) }
            catch { linkData.append(CliHostData(host: h, error: String(describing: error))) }
        }
        let linkMs = Int(Date().timeIntervalSince(t0) * 1000)
        let (a, cliMs) = await cliSnap
        let b = snapshotFromCli(linkData)

        let report = SnapshotDiff.compare(cli: a, link: b)
        let errors = a.errors.map { "cli: \($0)" } + b.errors.map { "link: \($0)" }
        if o.on("json") {
            Out.json(["hosts": conns.map(\.1.label), "cliMs": cliMs, "linkMs": linkMs, "clean": report.clean, "errors": errors,
                      "lines": report.lines])
            return
        }
        Out.line("hosts: \(conns.map { "\($0.1.label) (env \($0.2.name ?? "-"))" }.joined(separator: ", "))")
        Out.line("read time: CLI \(cliMs) ms, OrcaLink \(linkMs) ms (same moment, in parallel)")
        if !errors.isEmpty { Out.line("errors: \(errors.joined(separator: " | "))") }
        for l in report.lines { Out.line(l) }
        Out.line(report.clean ? "parity: clean" : "parity: differences found")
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
                   "title": a.title ?? NSNull(), "unread": a.unread, "updatedAt": a.updatedAt, "background": a.background]
              }]
         }]
    }
}
