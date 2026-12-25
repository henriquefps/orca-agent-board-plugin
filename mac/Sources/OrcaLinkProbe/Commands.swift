import AgentBoardCore
import AgentBoardLink
import Foundation
import OrcaLink

enum Commands {
    static let store = CredentialStore()

    static func connect(_ name: String, capabilities: [String] = ClientCapabilities.reader) async throws -> (OrcaLinkConnection, Double) {
        let t0 = Date()
        let c = try await Pairing.connect(name, store: store, options: .init(clientCapabilities: capabilities))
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

    /// Pairs this machine (`local`) or a paired environment (id or name from `orca environment list`) under the board's
    /// account, through `PairingRunner`: the local CLI, `--environment`, then SSH. The link stays in memory.
    static func boardPair(_ o: Options) async throws {
        let which = try o.arg(0, "<local|environment>")
        guard let path = OrcaCLI.resolve() else { throw ProbeError.failed("Orca CLI not found") }
        let cli = CliRunner(command: path)
        let envs = await cli.run(["environment", "list"])
        let targets = LinkTarget.targets(envs.json ?? .null)
        guard let t = targets.first(where: { $0.key == which || $0.environment.name == which }) else {
            throw ProbeError.usage("no host \"\(which)\"; known: \(targets.map { $0.environment.name ?? $0.key })")
        }
        let t0 = Date()
        let (r, route) = try await PairingRunner(cli: cli).pair(t, sshLogin: o.flag("ssh"), store: store)
        Out.secrets.append(r.credential.deviceToken)
        Out.line("paired \(t.host.label) as \(t.account) in \(Int(Date().timeIntervalSince(t0) * 1000)) ms via \(route)")
        Out.line("  endpoint     \(r.credential.endpoint)")
        Out.line("  runtime      \(r.status.runtimeId ?? "-")")
        Out.line("  device id    \(r.credential.pairedDeviceId ?? "-")")
        Out.line("  token        \(r.exchanged ? "exchanged (link retired)" : "the link's own")")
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
        await c.unsubscribeChat(sessionId, subscriptionId: sub.id)
        Out.line(found ? "done after \(frames) frames" : "no suggestion within \(Int(seconds)) s (\(frames) frames)")
    }

    /// Whether the chat is mid-turn, from whichever field this host's frame carries it in.
    static func workingState(_ f: LinkJSON) -> Bool? {
        for path in [["working"], ["batch", "working"], ["snapshot", "working"], ["page", "working"]] {
            var j = f
            for k in path { j = j[k] }
            if let b = j.optBool { return b }
        }
        return nil
    }

    // MARK: floating

    /// Compares the floating workspace's chats as the CLI path finds them (sqlite store + `agent show`) with
    /// `agentSession.subscribeStatus` sessions whose `workspaceId` is the floating workspace, and `agent.show`.
    static func floating(_ o: Options) async throws {
        let name = try o.arg(0, "<host>")
        let (c, _) = try await connect(name)
        defer { c.close() }
        let sub = c.subscribeStatus()
        Task { try? await Task.sleep(nanoseconds: 3_000_000_000); sub.cancel() }
        var sessions: [LinkJSON] = []
        do { for try await ev in sub.events where ev["type"].string == "snapshot" && !ev["sessions"].array.isEmpty { sessions = ev["sessions"].array; break } } catch {}
        sub.cancel()
        var byWs: [String: Int] = [:]
        for s in sessions { byWs[s["workspaceId"].string.isEmpty ? "?" : String(s["workspaceId"].string.prefix(40)), default: 0] += 1 }
        Out.line("sessions \(sessions.count); by workspaceId prefix:")
        for (k, v) in byWs.sorted(by: { $0.value > $1.value }).prefix(12) { Out.line("  \(v)\t\(k)") }
        let linkIds = sessions.filter { $0["workspaceId"].string == FLOATING_WORKSPACE_ID }.map(\.["sessionId"].string)
        let storeIds = FloatingStore.read() ?? []
        Out.line("floating via subscribeStatus: \(linkIds.count) \(linkIds.map { $0.prefix(8) })")
        Out.line("floating via sqlite store:   \(storeIds.count) \(storeIds.map { $0.prefix(8) })")
        if let first = storeIds.first {
            let r = try await c.call("agent.show", params: ["id": first], timeout: 10)
            Out.line("agent.show fields: \(r.object.keys.sorted()) places[0]: \(r["places"].array.first?.object.keys.sorted() ?? [])")
        }
        if let s = sessions.first(where: { $0["workspaceId"].string == FLOATING_WORKSPACE_ID }) { Out.line("session fields: \(s.object.keys.sorted())") }
    }

    // MARK: stream

    /// Any streaming method, printed as frame types and field names only (no values): for finding out what a
    /// stream covers. `--params '{"k":"v"}'`.
    static func stream(_ o: Options) async throws {
        let name = try o.arg(0, "<host>")
        let method = try o.arg(1, "<method>")
        let seconds = o.double("seconds", 30)
        let params: Any = o.flag("params").flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } ?? [String: Any]()
        let (c, _) = try await connect(name)
        defer { c.close() }
        let sub = c.subscribe(method, params: params)
        let t0 = Date()
        Task { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)); sub.cancel() }
        var n = 0
        do {
            for try await f in sub.events {
                n += 1
                func shape(_ j: LinkJSON, _ depth: Int) -> String {
                    if let o = j.raw as? [String: Any] { return depth > 1 ? "{…}" : "{" + o.keys.sorted().map { "\($0): \(shape(LinkJSON(o[$0]), depth + 1))" }.joined(separator: ", ") + "}" }
                    if let a = j.raw as? [Any] { return "[\(a.count)]" }
                    if j.raw is String { return "s" }
                    return j.isNull ? "null" : "v"
                }
                Out.line("\(Out.elapsed(since: t0)) \(f["type"].string.isEmpty ? "frame" : f["type"].string) \(shape(f, 0).prefix(600))")
            }
        } catch { Out.line("stream ended: \(error)") }
        Out.line("\(n) frames")
    }

    // MARK: raw

    /// One request's raw result as JSON (local use: it includes chat titles and messages; for recording fixtures,
    /// which are anonymized before they are committed). `--params '{"k":"v"}'`.
    static func raw(_ o: Options) async throws {
        let name = try o.arg(0, "<host>")
        let method = try o.arg(1, "<method>")
        let params: Any? = o.flag("params").flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) }
        let (c, _) = try await connect(name)
        defer { c.close() }
        let r = try await c.call(method, params: params, timeout: 60)
        Out.json(r.raw ?? NSNull())
    }

    // MARK: snapshot

    static func snapshot(_ o: Options) async throws {
        let name = try o.arg(0, "<host>")
        let envs = await EnvMap.load()
        let (c, ms) = try await connect(name)
        defer { c.close() }
        let (host, env) = envs.host(for: c.hostStatus?.runtimeId, fallbackName: name)
        let t0 = Date()
        let target = LinkTarget(key: env.id ?? name, host: host, environment: env)
        let data = try await LinkRead.hostData(c, target: target, localInstallationId: nil)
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

// MARK: Structured chats (local use: prints chat text)

extension Commands {
    /// `chat <host> <action> …`: drives one chat the way the phone board does. Only for throwaway chats.
    static func chat(_ o: Options) async throws {
        let name = try o.arg(0, "<host>")
        let action = try o.arg(1, "<action>")
        let (c, _) = try await connect(name, capabilities: ClientCapabilities.chat)
        defer { c.close() }
        func fence(_ sid: String) async throws -> Int64? {
            let r = try await c.call(ChatMethod.history, params: ["sessionId": sid, "direction": "tail", "limit": 1])
            return r["page"]["fence"].isNull ? nil : r["page"]["fence"].int
        }
        func show(_ w: ChatWrite) {
            switch w {
            case .accepted(let v): Out.line("accepted \(v)")
            case .refused(let code, let m): Out.line("refused \(code): \(m)")
            }
        }
        switch action {
        case "create":
            Out.line(try await c.chatCreate(worktree: try o.arg(2, "<worktree>"), agent: try o.arg(3, "<agent>")))
        case "send":
            let sid = try o.arg(2, "<session>")
            show(try await c.chatSend(sid, fence: try await fence(sid), text: try o.arg(3, "<text>"),
                                      imagePaths: o.flag("image").map { [$0] } ?? [], queue: o.flag("queue") != nil))
        case "cancel":
            let sid = try o.arg(2, "<session>")
            show(try await c.chatCancel(sid, fence: try await fence(sid)))
        case "approve":
            let sid = try o.arg(2, "<session>")
            show(try await c.chatApprove(sid, fence: try await fence(sid), itemId: try o.arg(3, "<item>"), revision: Int64(try o.arg(4, "<rev>")) ?? 1,
                                         optionId: try o.arg(5, "<option>")))
        case "option":
            let sid = try o.arg(2, "<session>")
            show(try await c.chatSetOption(sid, fence: try await fence(sid), key: try o.arg(3, "<key>"), value: try o.arg(4, "<value>")))
        case "answer":
            let sid = try o.arg(2, "<session>")
            let a = ChatAnswer(questionId: try o.arg(5, "<question>"), optionIds: o.flag("option").map { [$0] } ?? [], other: o.flag("other"))
            show(try await c.chatAnswer(sid, fence: try await fence(sid), itemId: try o.arg(3, "<item>"), revision: Int64(try o.arg(4, "<rev>")) ?? 1, answers: [a]))
        case "upload":
            let sid = try o.arg(2, "<session>")
            let path = try o.arg(3, "<file>")
            Out.line(try await c.chatUpload(sid, name: (path as NSString).lastPathComponent, bytes: try Data(contentsOf: URL(fileURLWithPath: path))))
        case "capture":
            // Every frame whole, one JSON per line, for fixtures.
            let sid = try o.arg(2, "<session>")
            let sub = c.subscribeChat(sid)
            let seconds = o.double("seconds", 30)
            Task { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)); sub.cancel() }
            do { for try await f in sub.events { print(String(decoding: (try? JSONSerialization.data(withJSONObject: f.raw ?? NSNull(), options: [.fragmentsAllowed, .withoutEscapingSlashes])) ?? Data(), as: UTF8.self)); fflush(stdout) } } catch { Out.err("ended: \(error)") }
            await c.unsubscribeChat(sid, subscriptionId: sub.id)
        default:
            throw RPCError(code: "usage", message: "chat <host> create|send|cancel|approve|answer|option|upload|capture …")
        }
    }
}
