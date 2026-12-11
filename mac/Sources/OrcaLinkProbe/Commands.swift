import AgentBoardCore
import Foundation
import OrcaLink

enum Commands {
    static let store = CredentialStore()

    static func connect(_ name: String) async throws -> (OrcaLinkConnection, Double) {
        let t0 = Date()
        let c = try await Pairing.connect(name, store: store)
        Out.secrets.append(c.credential.deviceToken)
        return (c, Date().timeIntervalSince(t0) * 1000)
    }

    // MARK: pair / hosts / forget

    /// Reads the access link from the argument, or stdin. Stdin may be `orca pair --json` output: the first
    /// `orca://pair…` string in it is used, so the link never has to appear on a command line or in a log.
    static func pair(_ o: Options) async throws {
        guard let name = o.flag("name"), !name.isEmpty else { throw ProbeError.usage("pair needs --name <host>") }
        var input = o.positional.first ?? "-"
        if input == "-" { input = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self) }
        let code = extractLink(input) ?? input
        if let offer = try? PairingOffer.parse(code) { Out.secrets.append(offer.deviceToken) }
        let t0 = Date()
        let r = try await Pairing.pair(code: code, name: name, store: store)
        Out.secrets.append(r.credential.deviceToken)
        Out.line("paired \(name) in \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
        Out.line("  endpoint     \(r.credential.endpoint)")
        Out.line("  host key     \(Redact.fingerprint(r.credential.hostPublicKeyB64)) (pinned)")
        Out.line("  runtime      \(r.status.runtimeId ?? "-")")
        Out.line("  device id    \(r.credential.pairedDeviceId ?? "-")")
        Out.line("  token        \(r.exchanged ? "exchanged for one generated here (link retired)" : "the link's own (host lacks pairing.ticket-exchange.v1)")")
        Out.line("  stored in    Keychain service \(CredentialStore.defaultService), account \(name)")
        Out.line("  suggestions  \(r.status.supports(HostCapability.promptSuggestions) ? "advertised" : "not advertised")")
    }

    static func extractLink(_ s: String) -> String? {
        if let obj = try? JSONSerialization.jsonObject(with: Data(s.utf8)) { return firstLink(obj) }
        return nil
    }

    private static func firstLink(_ v: Any) -> String? {
        if let s = v as? String, s.lowercased().hasPrefix("orca://pair") { return s }
        if let d = v as? [String: Any] { for k in d.keys.sorted() { if let f = firstLink(d[k]!) { return f } } }
        if let a = v as? [Any] { for x in a { if let f = firstLink(x) { return f } } }
        return nil
    }

    static func hosts() throws {
        let names = try store.names()
        if names.isEmpty { Out.line("no paired hosts"); return }
        for n in names {
            if let c = try? store.load(n) {
                Out.secrets.append(c.deviceToken)
                Out.line("\(n)\t\(c.endpoint)\truntime \(c.runtimeId ?? "-")\tdevice \(c.pairedDeviceId ?? "-")\tpaired \(ISO8601DateFormatter().string(from: c.pairedAt))")
            } else {
                Out.line("\(n)\t(unreadable)")
            }
        }
    }

    static func forget(_ o: Options) throws {
        let name = try o.arg(0, "<host>")
        let device = (try? store.load(name))?.pairedDeviceId
        try store.delete(name)
        Out.line("deleted \(name) from the Keychain. The host still lists the device\(device.map { " (\($0))" } ?? ""); revoke it there with `orca pair revoke <id>`.")
    }

    // MARK: status

    static func status(_ o: Options) async throws {
        let name = try o.arg(0, "<host>")
        let (c, ms) = try await connect(name)
        defer { c.close() }
        let s = c.hostStatus!
        Out.line("\(name): connected in \(Int(ms)) ms (dial + E2EE v2 + auth + status.get)")
        Out.line("  endpoint      \(c.credential.endpoint)")
        Out.line("  runtime       \(s.runtimeId ?? "-")")
        Out.line("  cipher        \(c.cipher.rawValue)")
        Out.line("  device scope  \(s.raw["deviceScope"].optString ?? "-")")
        let notable: [(String, String)] = [
            (HostCapability.promptSuggestions, "prompt suggestions on agentSession.subscribe"),
            (HostCapability.ticketExchange, "pairing ticket exchange"),
            (HostCapability.aes256Gcm, "AES-256-GCM frames"),
            (HostCapability.tokenCapabilities, "client capabilities on token auth"),
            ("agent-session.structured.v1", "structured chats"),
        ]
        Out.line("  capabilities  \(s.capabilities.count) advertised")
        for (cap, what) in notable { Out.line("    \(s.supports(cap) ? "yes" : "no ")  \(cap)  (\(what))") }
        let keys = s.raw.object.keys.sorted()
        Out.line("  status.get    fields: \(keys.joined(separator: ", "))")
        if o.on("verbose") { for cap in s.capabilities.sorted() { Out.line("    \(cap)") } }
        let st = c.stats
        Out.line("  frames        in \(st.framesIn) (\(st.bytesIn) B, \(st.compressedFrames) compressed), out \(st.framesOut)")
    }

    // MARK: watch

    static func watch(_ o: Options) async throws {
        let name = try o.arg(0, "<host>")
        let seconds = o.double("seconds", 60)
        let (c, ms) = try await connect(name)
        defer { c.close() }
        Out.line("\(name): connected in \(Int(ms)) ms; watching agentSession.subscribeStatus for \(Int(seconds)) s")
        let sub = c.subscribeStatus()
        let t0 = Date()
        Task { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)); sub.cancel() }
        var events = 0, snapshots = 0
        do {
            for try await ev in sub.events {
                let type = ev["type"].string
                switch type {
                case "snapshot":
                    snapshots += 1
                    let sessions = ev["sessions"].array
                    var byStatus: [String: Int] = [:]
                    for s in sessions { byStatus[s["status"].string.isEmpty ? "?" : s["status"].string, default: 0] += 1 }
                    let summary = byStatus.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
                    Out.line("\(Out.elapsed(since: t0)) snapshot: \(sessions.count) chats (\(summary)); names \(ev["conversationNames"].array.count)")
                    if Out.debug, let first = sessions.first { Out.line("           session fields: \(first.object.keys.sorted().joined(separator: ", "))") }
                case "status":
                    events += 1
                    Out.line("\(Out.elapsed(since: t0)) \(describe(ev["session"]))")
                default:
                    events += 1
                    Out.line("\(Out.elapsed(since: t0)) \(type.isEmpty ? "frame" : type): fields \(ev.object.keys.sorted().joined(separator: ", "))")
                }
            }
        } catch {
            Out.line("stream ended: \(error)")
        }
        let st = c.stats
        Out.line("done: \(snapshots) snapshot(s), \(events) event(s); frames in \(st.framesIn) (\(st.bytesIn) B, \(st.compressedFrames) compressed), keepalives \(st.keepalives)")
    }

    /// One status event, redacted: no prompt text beyond its first words, titles shortened.
    static func describe(_ s: LinkJSON) -> String {
        let sid = String(s["sessionId"].string.prefix(8))
        let agent = s["agent"].optString ?? "?"
        let status = s["status"].optString ?? "?"
        var parts = ["status \(sid) \(agent) \(status)"]
        if s["awaitingUser"].isTrue { parts.append("awaiting-user") }
        if let t = s["conversationName"].optString { parts.append("title “\(Redact.firstWords(t, 3))”") }
        if let p = s["latestPrompt"].optString { parts.append("prompt “\(Redact.firstWords(p, 2))”") }
        if !s["failure"].isNull { parts.append("failure") }
        return parts.joined(separator: "  ")
    }

    // MARK: suggestion

    static func suggestion(_ o: Options) async throws {
        let name = try o.arg(0, "<host>")
        let sessionId = try o.arg(1, "<orca_session_id>")
        let seconds = o.double("seconds", 180)
        let (c, ms) = try await connect(name)
        defer { c.close() }
        let (sub, declared) = c.subscribeSession(sessionId, promptSuggestions: true)
        Out.line("\(name): connected in \(Int(ms)) ms; subscribed to \(sessionId.prefix(8)) (promptSuggestions \(declared ? "declared" : "not advertised by host, not declared")); up to \(Int(seconds)) s")
        let t0 = Date()
        Task { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)); sub.cancel() }
        var wasWorking: Bool?
        var turnEndedAt: Date?
        var frames = 0
        var found = false
        do {
            for try await f in sub.events {
                frames += 1
                let type = f["type"].string
                let working = workingState(f)
                var notes: [String] = []
                if let w = working {
                    if wasWorking == true, !w { turnEndedAt = Date(); notes.append("turn ended") }
                    if wasWorking != true, w { notes.append("turn started") }
                    wasWorking = w
                }
                let hasField = f.object.keys.contains("promptSuggestion")
                let suggestion = f["promptSuggestion"]
                if hasField { notes.append(suggestion.isNull ? "promptSuggestion null" : "promptSuggestion SET") }
                if Out.debug || !notes.isEmpty || frames <= 2 {
                    Out.line("\(Out.elapsed(since: t0)) \(type.isEmpty ? "frame" : type)\(working.map { " working=\($0)" } ?? "")\(notes.isEmpty ? "" : "  " + notes.joined(separator: "; "))")
                }
                if Out.debug, frames <= 3 { Out.line("           fields: \(f.object.keys.sorted().joined(separator: ", "))") }
                if hasField, !suggestion.isNull {
                    let text = suggestion["text"].string
                    let latency = turnEndedAt.map { String(format: "%.2f s after the turn ended", Date().timeIntervalSince($0)) } ?? "turn end not observed on this subscription"
                    Out.line("SUGGESTION “\(Redact.firstWords(text, 4))” (\(text.count) chars, id \(suggestion["id"].string.prefix(8))) — \(latency)")
                    found = true
                    break
                }
            }
        } catch {
            Out.line("stream ended: \(error)")
        }
        sub.cancel()
        await c.unsubscribeSession(sessionId)
        Out.line(found ? "done after \(frames) frames" : "no suggestion within \(Int(seconds)) s (\(frames) frames)")
    }

    /// Whether the chat is mid-turn, from whichever field this host's frame carries it in.
    static func workingState(_ f: LinkJSON) -> Bool? {
        for path in [["working"], ["batch", "working"], ["snapshot", "working"], ["page", "working"]] {
            var j = f
            for k in path { j = j[k] }
            if let b = j.raw as? NSNumber, CFGetTypeID(b) == CFBooleanGetTypeID() { return b.boolValue }
        }
        return nil
    }

    // MARK: snapshot

    static func snapshot(_ o: Options) async throws {
        let name = try o.arg(0, "<host>")
        let envs = await EnvMap.load()
        let (c, ms) = try await connect(name)
        defer { c.close() }
        let (host, env) = envs.host(for: c.hostStatus?.runtimeId, fallbackName: name)
        let t0 = Date()
        let data = try await LinkRead.hostData(c, host: host, environment: env, localInstallationId: nil)
        let snap = snapshotFromCli([data])
        let readMs = Int(Date().timeIntervalSince(t0) * 1000)
        if o.on("json") { Out.json(Parity.snapshotJSON(snap)); return }
        let agents = snap.workspaces.flatMap(\.agents)
        var states: [String: Int] = [:]
        for a in agents { states[a.state.rawValue, default: 0] += 1 }
        Out.line("\(name) → board host \"\(host.label)\" (env \(env.name ?? "-")): connected in \(Int(ms)) ms, read in \(readMs) ms")
        Out.line("  workspaces \(snap.workspaces.count), agents \(agents.count) (\(states.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")))")
        Out.line("  projects \(Set(snap.workspaces.map(\.project)).count), unread workspaces \(snap.workspaces.filter(\.unread).count), with PRs \(snap.workspaces.filter { !$0.prs.isEmpty }.count), children \(snap.workspaces.filter { $0.parentId != nil }.count), bots \(snap.workspaces.filter { $0.bot != nil }.count)")
        if !snap.errors.isEmpty { Out.line("  errors: \(snap.errors)") }
        let st = c.stats
        Out.line("  frames in \(st.framesIn) (\(st.bytesIn) B, \(st.compressedFrames) compressed)")
    }
}

/// Which Orca environment (as `orca environment list` names it) an OrcaLink host is, matched by runtime id.
struct EnvMap {
    var envList: JSON
    var localRuntimeId: String?
    var cli: CliRunner?

    static func load() async -> EnvMap {
        guard let path = OrcaCLI.resolve() else { return EnvMap(envList: .null, localRuntimeId: nil, cli: nil) }
        let run = CliRunner(command: path)
        let envs = await run.run(["environment", "list"])
        let raw = await run.runRaw(["status"], timeout: 15)
        let local = JSON.parse(raw.stdout)?["_meta"]["runtimeId"].optString
        return EnvMap(envList: envs.json ?? .null, localRuntimeId: local, cli: run)
    }

    /// The board's CliHost for this runtime and the environment the CLI would annotate its rows with.
    func host(for runtimeId: String?, fallbackName: String) -> (CliHost, WorkspaceAddress.Environment) {
        if let runtimeId, runtimeId == localRuntimeId {
            return (CliHost(env: "local", label: LOCAL_HOST), .local)
        }
        let hosts = hostsFromEnvironments(envList)
        if let runtimeId, let e = envList["environments"].array.first(where: { $0["runtimeId"].string == runtimeId }),
           let h = hosts.first(where: { $0.id == e["id"].optString }) {
            return (h, .init(id: e["id"].optString, name: e["name"].optString))
        }
        return (CliHost(env: fallbackName, label: fallbackName), .init(id: nil, name: nil))
    }
}

enum LinkRead {
    /// One host's `worktree.ps` and `repo.list` over OrcaLink, shaped like the CLI's answers.
    static func hostData(_ c: OrcaLinkConnection, host: CliHost, environment: WorkspaceAddress.Environment,
                         localInstallationId: String?) async throws -> CliHostData {
        async let ps = c.worktreePs()
        async let repos = c.repoList()
        let psJ = try await ps, reposJ = try await repos
        var obj = psJ.object
        let rows = (psJ["worktrees"].raw as? [[String: Any]]) ?? []
        obj["worktrees"] = WorkspaceAddress.annotate(rows: rows, environment: environment, localInstallationId: localInstallationId)
        return CliHostData(host: host, ps: JSON(obj), repos: reposFromCli(host: host.label, JSON(reposJ.raw)))
    }
}
