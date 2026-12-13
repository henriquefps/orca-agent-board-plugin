import AgentBoardCore
import AgentBoardLink
import Foundation

// The interface's intents (linux/docs/engine-protocol.md, "Intents"): one JSON line each, answered with a `reply`
// when it carries an `id`.

extension Engine {
    /// Handles one line from the interface. Quick intents change the state at once; slow ones (opening, renaming,
    /// pairing) run on and reply when they end. Returns false for `quit`.
    @discardableResult
    public func handle(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        guard let msg = WireValue.parse(Data(trimmed.utf8)), msg.object != nil else {
            reply(nil, .failure(.bad("Not a JSON object.")))
            return true
        }
        let id = msg["id"].flatMap { $0.string ?? $0.int.map(String.init) }
        guard let type = msg["type"]?.string else { reply(id, .failure(.bad("Missing type."))); return true }
        if type == "quit" { reply(id, .success([:])); return false }
        if let quick = Self.quick[type] {
            do { reply(id, .success(try quick(self, msg))) } catch let e as IntentError { reply(id, .failure(e)) } catch {
                reply(id, .failure(IntentError("failed", "\(error)")))
            }
            return true
        }
        guard let slow = Self.slow[type] else { reply(id, .failure(IntentError("unknown_intent", "Unknown intent \(type)."))); return true }
        Task {
            do { reply(id, .success(try await slow(self, msg))) } catch let e as IntentError { reply(id, .failure(e)) } catch {
                reply(id, .failure(IntentError("failed", "\(error)")))
            }
        }
        return true
    }

    func reply(_ id: String?, _ r: Result<[String: WireValue], IntentError>) {
        switch r {
        case .success(let result):
            guard let id else { return }
            send(Wire.line(["type": WireValue.string("reply"), "id": .string(id), "ok": .bool(true), "result": .object(result)]))
        case .failure(let e):
            log("intent failed: \(e.code): \(e.message)")
            guard let id else { return }
            send(Wire.line(["type": WireValue.string("reply"), "id": .string(id), "ok": .bool(false),
                            "error": .object(["code": .string(e.code), "message": .string(e.message)])]))
        }
    }

    typealias Quick = @MainActor (Engine, WireValue) throws -> [String: WireValue]
    typealias Slow = @MainActor (Engine, WireValue) async throws -> [String: WireValue]

    static func str(_ m: WireValue, _ k: String) throws -> String {
        guard let s = m[k]?.string else { throw IntentError.bad("\(k) must be a string.") }
        return s
    }
    static func flag(_ m: WireValue, _ k: String) throws -> Bool {
        guard let b = m[k]?.bool else { throw IntentError.bad("\(k) must be true or false.") }
        return b
    }

    static let quick: [String: Quick] = [
        "board.setView": { e, m in
            guard let v = ViewName(rawValue: try str(m, "view")) else { throw IntentError.bad("Unknown view.") }
            let was = e.inputs.view
            e.inputs.view = v
            if v == .runs && was != .runs { Task { await e.refreshRuns() } }
            e.changed(); return [:]
        },
        "board.togglePill": { e, m in
            guard let k = FilterKey(rawValue: try str(m, "key")), k != .review || e.inputs.view == .runs else { throw IntentError.bad("Unknown pill.") }
            e.updatePrefs { $0.filters[k].toggle() }; return [:]
        },
        "board.setRecentDays": { e, m in
            guard let d = m["days"]?.int, RECENT_PERIODS.contains(d) else { throw IntentError.bad("days must be one of \(RECENT_PERIODS).") }
            e.updatePrefs { $0.filters.recentDays = d; $0.filters.recent = true }; return [:]
        },
        "board.search": { e, m in e.inputs.search = try str(m, "text"); e.changed(); return [:] },
        "board.setHost": { e, m in
            let h = try str(m, "host")
            guard h.isEmpty || e.inputs.snapshot.hosts.contains(h) else { throw IntentError.notFound("No machine named \(h) on the board.") }
            e.updatePrefs { $0.host = h }; return [:]
        },
        "board.setGroup": { e, m in let k = try str(m, "key"), o = try flag(m, "open"); e.updatePrefs { $0.setGroup(k, open: o) }; return [:] },
        "board.toggleGroup": { e, m in
            let k = try str(m, "key")
            e.updatePrefs { $0.setGroup(k, open: $0.closedGroups.contains(k)) }; return [:]
        },
        "board.toggleAll": { e, _ in
            let f = e.inputs.family
            let keys: [String]
            if e.inputs.view == .runs {
                keys = ViewModels.runsContentNow(e.inputs, f).groupKeys
            } else {
                keys = boardContent(e.inputs.snapshot, f, e.inputs.query, pinBots: e.prefs.showBotsBoard).groupKeys
            }
            e.updatePrefs { $0.closedGroups = toggleAll(keys: keys, closed: $0.closedGroups) }; return [:]
        },
        "board.toggleBot": { e, m in
            let k = try str(m, "key")
            e.updatePrefs { if $0.expandedBots.contains(k) { $0.expandedBots.remove(k) } else { $0.expandedBots.insert(k) } }; return [:]
        },
        "runs.toggleTasks": { e, m in
            let k = try str(m, "key")
            if e.inputs.expandedRuns.contains(k) { e.inputs.expandedRuns.remove(k) } else { e.inputs.expandedRuns.insert(k) }
            e.changed(); return [:]
        },
        "runs.showOlder": { e, m in
            let on = try flag(m, "on")
            if on != e.inputs.showOlderRuns { e.inputs.showOlderRuns = on; Task { await e.refreshRuns() } }
            e.changed(); return [:]
        },
        "board.refresh": { e, _ in
            Task { await e.refresh(); if e.inputs.view == .runs { await e.refreshRuns() } }
            return [:]
        },
        "switcher.query": { e, m in
            let vm = ViewModels.switcher(e.inputs, query: try str(m, "text"))
            let data = (try? Wire.encoder.encode(vm)) ?? Data()
            return (WireValue.parse(data)?.object) ?? [:]
        },
        "profiles.set": { e, m in
            let id = try str(m, "id")
            guard id.isEmpty || e.prefs.profiles.contains(where: { $0.id == id }) else { throw IntentError.notFound("No profile with this id.") }
            e.updatePrefs { $0.activeProfile = id }; return [:]
        },
        "profiles.save": { e, m in
            guard let list = m["profiles"]?.array else { throw IntentError.bad("profiles must be a list.") }
            let ps = try list.map { v -> BoardProfile in
                guard let name = v["name"]?.string?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { throw IntentError.bad("Each profile needs a name.") }
                let members = v["members"]?.strings ?? []
                if let id = v["id"]?.string, !id.isEmpty { return BoardProfile(id: id, name: name, members: members) }
                return BoardProfile(name: name, members: members)
            }
            e.updatePrefs { $0.profiles = ps }
            return ["ids": .array(ps.map { .string($0.id) })]
        },
        "profiles.toggleMember": { e, m in
            let pid = try str(m, "profile"), key = try str(m, "key")
            guard let i = e.prefs.profiles.firstIndex(where: { $0.id == pid }) else { throw IntentError.notFound("No profile with this id.") }
            e.updatePrefs { $0.profiles[i] = toggleMember($0.profiles[i], key) }; return [:]
        },
        "settings.set": { e, m in try e.setSetting(try str(m, "key"), m["value"] ?? .null); return [:] },
        "settings.zoom": { e, m in
            let a: Zoom.Action
            switch try str(m, "action") { case "in": a = .zoomIn; case "out": a = .zoomOut; case "actual": a = .actualSize
            default: throw IntentError.bad("action must be in, out or actual.") }
            e.updatePrefs { $0.zoom(a) }
            return ["zoom": .int(Int64(e.prefs.zoom))]
        },
        "machines.list": { e, _ in
            e.inputs.links = e.opts.links?.all ?? []
            let data = (try? Wire.encoder.encode(ViewModels.machines(e.inputs))) ?? Data()
            return (WireValue.parse(data)?.object) ?? [:]
        },
        "machines.setLogin": { e, m in
            let key = try str(m, "key"), login = try str(m, "login").trimmingCharacters(in: .whitespaces)
            guard e.opts.links?.status(key) != nil else { throw IntentError.notFound("No machine with this key.") }
            e.updatePrefs { if login.isEmpty { $0.pairLogins[key] = nil } else { $0.pairLogins[key] = login } }; return [:]
        },
    ]

    static let slow: [String: Slow] = [
        "agent.open": { e, m in
            let wid = try str(m, "workspaceId")
            guard let w = e.inputs.snapshot.workspaces.first(where: { $0.id == wid }) else { throw IntentError.notFound("No workspace with this id on the board.") }
            var a: BoardAgent?
            if let aid = m["agentId"]?.string {
                guard let hit = w.agents.first(where: { $0.id == aid }) else { throw IntentError.notFound("No agent with this id in the workspace.") }
                a = hit
            } else {
                a = w.agents.first(where: \.home) ?? w.agents.first
            }
            let r = await e.open(a, in: w)
            let front = m["bringToFront"]?.bool ?? e.prefs.bringOrcaToFront
            return ["opened": .bool(r.opened), "activate": .bool(r.activate && front), "reply": .string(r.lastReveal ?? "")]
        },
        "switcher.choose": { e, m in
            let key = try str(m, "key")
            guard let (a, w) = e.target(switcherKey: key) else { throw IntentError.notFound("Nothing with this key on the board.") }
            let r = await e.open(a, in: w, remember: key)
            let front = m["bringToFront"]?.bool ?? e.prefs.bringOrcaToFront
            return ["opened": .bool(r.opened), "activate": .bool(r.activate && front), "reply": .string(r.lastReveal ?? "")]
        },
        "agent.rename": { e, m in
            let sent = try await e.rename(agentId: try str(m, "agentId"), title: try str(m, "title"))
            return ["sent": .bool(sent)]
        },
        "agent.markRead": { e, m in try await e.markRead(workspaceId: try str(m, "workspaceId")); return [:] },
        "machines.pair": { e, m in try await e.pair(key: try str(m, "key")) },
        "machines.unpair": { e, m in try await e.unpair(key: try str(m, "key")) },
        "machines.add": { e, m in
            try await e.addMachine(name: try str(m, "name"), login: try str(m, "login"), address: m["address"]?.string)
        },
    ]

    /// `settings.set`: one of the `settings.values` keys.
    func setSetting(_ key: String, _ v: WireValue) throws {
        func b() throws -> Bool { guard let x = v.bool else { throw IntentError.bad("\(key) takes true or false.") }; return x }
        func d() throws -> Double {
            guard let x = v.double, BoardPrefs.widthRange.contains(x) else { throw IntentError.bad("\(key) takes a number in \(BoardPrefs.widthRange).") }
            return x
        }
        switch key {
        case "defaultView":
            guard let x = v.string.flatMap(ViewName.init(rawValue:)) else { throw IntentError.bad("Unknown view.") }
            updatePrefs { $0.defaultView = x }
        case "appearance":
            guard let x = v.string.flatMap(AppearanceChoice.init(rawValue:)) else { throw IntentError.bad("Unknown appearance.") }
            updatePrefs { $0.appearance = x }
        case "cliPath":
            guard let x = v.string else { throw IntentError.bad("cliPath takes a string.") }
            updatePrefs { $0.cliPath = x.trimmingCharacters(in: .whitespaces) }
        case "floatingChats": let x = try b(); updatePrefs { $0.floatingChats = x }
        case "bringOrcaToFront": let x = try b(); updatePrefs { $0.bringOrcaToFront = x }
        case "showBotsBoard": let x = try b(); updatePrefs { $0.showBotsBoard = x }
        case "switcherEnabled": let x = try b(); updatePrefs { $0.switcherEnabled = x }
        case "notifyNeedsYou": let x = try b(); updatePrefs { $0.notifyNeedsYou = x }
        case "zoom":
            guard let x = v.int else { throw IntentError.bad("zoom takes a number.") }
            updatePrefs { $0.zoom = Zoom.clamp(x) }
        case "minWidth": let x = try d(); updatePrefs { $0.minWidth = x }
        case "maxWidth": let x = try d(); updatePrefs { $0.maxWidth = x }
        case "hidden":
            guard let ids = v.strings else { throw IntentError.bad("hidden takes a list of card element ids.") }
            let set = Set(ids.compactMap(CardElement.init(rawValue:)))
            guard set.count == Set(ids).count else { throw IntentError.bad("Unknown card element.") }
            updatePrefs { $0.hidden = set }
        default: throw IntentError.bad("Unknown setting \(key).")
        }
    }
}
