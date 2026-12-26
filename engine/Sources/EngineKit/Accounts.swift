import AgentBoardCore
import AgentBoardLink
import Foundation
import OrcaLink

// `usage.accounts`: what is left of each account's plan limits, for the phone's usage sheet (docs/phone.md, "Usage of
// each account"). Every computer's Orca keeps this state for its own status bar and gives it to paired devices with
// `accounts.list`, which names no chat: nothing is written, created or started. `refreshUsage: false` answers what the
// computer already has; `refreshProvider: claude` makes it ask Anthropic once for each of its Claude accounts, and
// starts no agent's program (a refresh of every provider would run Codex and Antigravity).

/// A computer whose accounts the sheet asks for: how to read them, or why it can't be asked now.
struct AccountHost: Sendable {
    var host: String
    var down: String?
    var read: @Sendable (_ refresh: Bool) async throws -> LinkJSON
}

/// One account as one computer reports it.
struct HostAccount: Sendable {
    var email: String?
    /// The organization (Claude) or workspace (Codex): one e-mail can have several, each with its own limits.
    var org: String?
    var active: Bool
    var usage: ChatUsage
    /// When the reading was taken (Unix ms); nil with no reading yet.
    var at: Double?
}

struct AccountComputer: Encodable, Equatable {
    var host: String
    /// New chats there run on this account.
    var active: Bool
}

/// A card of the sheet: `usage`'s fields are the chat's `/usage` ones.
struct AccountCard: Encodable {
    var provider: String
    var account: ChatUsage.Account?
    var windows: [ChatUsage.Window]
    var state: String?
    var error: String?
    var payPerUse: Bool
    var at: Double?
    var computers: [AccountComputer]
}

struct AccountsMissing: Encodable, Equatable { var host: String; var reason: String }
struct AccountsVM: Encodable { var accounts: [AccountCard]; var missing: [AccountsMissing] }

enum Accounts {
    /// The accounts one computer's `accounts.list` names, with the reading of each.
    static func read(_ j: LinkJSON) -> [HostAccount] {
        let limits = j["rateLimits"]
        return ["claude", "codex"].flatMap { provider -> [HostAccount] in
            let roster = j[provider], byRuntime = roster["activeAccountIdsByRuntime"], target = limits["\(provider)Target"]
            let selected = byRuntime.isNull ? roster["activeAccountId"].optString : byRuntime["host"].optString
            let inUse = Set([selected].compactMap { $0 } + byRuntime["wsl"].object.values.compactMap { $0 as? String })
            let readings: [(cached: String?, limits: LinkJSON)] = [(nil, limits[provider])]
                + limits[provider == "claude" ? "inactiveClaudeAccounts" : "inactiveCodexAccounts"].array.map { ($0["accountId"].optString, $0["rateLimits"]) }

            var found = roster["accounts"].array.map { a -> HostAccount in
                let id = a["id"].optString, runtime = a["managedAuthRuntime"].optString ?? a["managedHomeRuntime"].optString ?? "host"
                let r = reading(readings, id: id, runtime: runtime, distro: a["wslDistro"].string, selected: selected)
                var one = account(["kind": "managed", "email": a["email"].string, "displayName": a["displayName"].string], provider, r,
                                  active: id.map(inUse.contains) ?? false)
                one.org = a["organizationUuid"].optString ?? a["workspaceAccountId"].optString ?? a["providerAccountId"].optString
                if one.usage.windows.isEmpty, a["needsSignIn"].isTrue { one.usage.error = L("Not signed in") }
                return one
            }
            // The agent's own login on the computer ("System default").
            let runtime = target["runtime"].optString ?? "host", own = roster["systemDefault"]
            let email = runtime == "host" ? roster["systemDefaultEmail"].optString ?? own["email"].optString : nil
            let r = reading(readings, id: nil, runtime: runtime, distro: target["wslDistro"].string, selected: selected)
            var system = account(["kind": "system", "email": email ?? ""], provider, r, active: selected == nil)
            system.org = roster["systemDefaultOrganizationUuid"].optString ?? own["workspaceAccountId"].optString ?? own["providerAccountId"].optString
            // With another account selected it shows once the computer has read it; with no login there is nothing to show.
            let signedOut = email == nil && (provider == "codex" || system.usage.state == "unavailable")
            if !system.usage.windows.isEmpty || system.usage.payPerUse || (system.active && !signedOut) { found.append(system) }
            return found
        } + antigravity(limits)
    }

    /// Antigravity's accounts that have a reading: the saved ones, else the one signed in.
    private static func antigravity(_ limits: LinkJSON) -> [HostAccount] {
        let saved = limits["antigravityAccounts"].array.map { ($0, $0["rateLimits"], $0["active"].isTrue) }
        let now = limits["antigravity"], all = saved.isEmpty ? [(now["usageMetadata"]["account"], now, true)] : saved
        return all.map { a, l, active in
            account(["kind": "managed", "email": a["email"].string, "displayName": a["displayName"].string], "antigravity", l, active: active)
        }.filter { !$0.usage.windows.isEmpty || $0.usage.payPerUse }
    }

    private static func account(_ named: [String: Any], _ provider: String, _ limits: LinkJSON?, active: Bool) -> HostAccount {
        let meta = limits?["usageMetadata"] ?? LinkJSON(nil), method = meta["chatBilledMethod"].optString ?? (meta["apiKeyBilling"].isTrue ? "apiKey" : nil)
        var usage = ChatUsage(LinkJSON(["status": "ok", "account": method.map { ["kind": "billing", "method": $0] } ?? named, "rateLimits": limits?.object ?? [:]]))
        usage.provider = provider
        usage.payPerUse = method != nil
        let at = limits?["updatedAt"].raw as? NSNumber
        return HostAccount(email: usage.payPerUse ? nil : usage.account?.email, org: nil, active: active, usage: usage, at: at.flatMap { $0.doubleValue > 0 ? $0.doubleValue : nil })
    }

    /// The newest reading that names this account: by the login it says it used (Orca's rule; the selected account can
    /// change while a reading is on its way), or on an older Orca, which names none, by where it is kept.
    private static func reading(_ all: [(cached: String?, limits: LinkJSON)], id: String?, runtime: String, distro: String, selected: String?) -> LinkJSON? {
        all.compactMap { cached, l -> LinkJSON? in
            guard !l.isNull else { return nil }
            let meta = l["usageMetadata"], own = meta["readingAccount"]
            let tried = [own, meta["attemptedAccount"], meta["authFailureAccount"]].first { !$0.isNull }
            guard let slot = tried else { return (cached ?? selected) == id ? l : nil }
            guard slot["accountId"].optString == id, (slot["runtime"].optString ?? "host") == runtime,
                  runtime == "host" || slot["wslDistro"].string.lowercased() == distro.lowercased() else { return nil }
            if !own.isNull { return l }
            // A failed try that names no reading: its windows may be another account's.
            guard l["status"].string != "ok" else { return nil }
            return LinkJSON(l.object.filter { !["session", "weekly", "fableWeekly", "monthly", "buckets"].contains($0.key) })
        }.max { $0["updatedAt"].int < $1["updatedAt"].int }
    }

    /// One card per account: computers that report the same e-mail (and organization, where both say it) share it, with
    /// the newest reading that has windows. An account without a name stays its computer's own.
    static func cards(_ hosts: [(host: String, accounts: [HostAccount])], now: Double) -> [AccountCard] {
        var merged: [(first: HostAccount, computers: [AccountComputer])] = []
        for (host, accounts) in hosts {
            for a in accounts {
                let same = merged.firstIndex { m in
                    guard m.first.usage.provider == a.usage.provider, let x = m.first.email, let y = a.email else { return false }
                    return x.lowercased() == y.lowercased() && (m.first.org == nil || a.org == nil || m.first.org == a.org)
                }
                guard let i = same else { merged.append((a, [AccountComputer(host: host, active: a.active)])); continue }
                let kept = merged[i].first
                let newer = (a.usage.windows.isEmpty ? 0 : 1, a.at ?? 0) > (kept.usage.windows.isEmpty ? 0 : 1, kept.at ?? 0)
                var best = newer ? a : kept
                // The name someone gave it, on whichever computer; a saved account before the agent's own login.
                best.usage.account = [kept, a].map(\.usage.account).max { rank($0) < rank($1) } ?? nil
                best.org = kept.org ?? a.org
                merged[i].first = best
                if let n = merged[i].computers.firstIndex(where: { $0.host == host }) { merged[i].computers[n].active = merged[i].computers[n].active || a.active }
                else { merged[i].computers.append(AccountComputer(host: host, active: a.active)) }
            }
        }
        let cards = merged.map { m, computers in
            AccountCard(provider: m.usage.provider ?? "claude", account: m.usage.account, windows: m.usage.windows.map { w in
                // As Orca reads it: a window whose reset passed is empty until the next reading.
                guard let r = w.resetsAt, r <= now else { return w }
                var empty = w
                empty.usedPercent = 0; empty.resetsAt = nil
                return empty
            }, state: m.usage.state, error: m.usage.error, payPerUse: m.usage.payPerUse, at: m.at, computers: computers.filter(\.active) + computers.filter { !$0.active })
        }
        let order = ["claude", "codex", "antigravity"]
        return order.flatMap { p in
            let own = cards.filter { $0.provider == p }
            return own.filter { $0.computers[0].active } + own.filter { !$0.computers[0].active }
        }
    }

    private static func rank(_ a: ChatUsage.Account?) -> Int { a?.kind != "managed" ? 0 : a?.displayName == nil ? 1 : 2 }

    /// Why a computer gave no accounts, in the sheet's words; never the host's own text, which may name a path.
    static func reason(_ error: Error) -> String {
        guard let e = error as? RPCError else { return L("Offline") }
        switch e.code {
        case "runtime_timeout": return L("No answer from this computer.")
        case "remote_runtime_unavailable": return L("Offline")
        case "method_not_found", "forbidden", "unauthorized": return L("This computer's Orca doesn't show account usage to paired devices.")
        default: return L("This computer's Orca couldn't read its accounts.")
        }
    }
}

extension Engine {
    func accountHosts() -> [AccountHost] {
        if let hosts = accountHostsOverride { return hosts }
        if opts.demo { return Demo.accountHosts }
        return (opts.links?.all ?? []).map { st in
            let link = opts.links?.link(st.key)
            let down: String? = switch st.phase {
            case .connected: nil
            case .unpaired, .stopped: L("Not paired with the computer that serves the phone.")
            case .connecting: L("Connecting…")
            case .waiting: L("Offline")
            case .refused: L("It refused the connection: pair it again.")
            }
            return AccountHost(host: st.label, down: down) { refresh in
                guard let link else { throw LinkReadError.notConnected }
                // The host takes at most about 25 s to refresh.
                return try await link.call("accounts.list", params: refresh ? ["refreshUsage": true, "refreshProvider": "claude"] : ["refreshUsage": false], timeout: refresh ? 40 : 10)
            }
        }
    }

    /// Every computer's accounts at once, one card each. A computer slow to refresh still gives what it has.
    func usageAccounts(refresh: Bool) async -> AccountsVM {
        let started = Date(), hosts = accountHosts()
        let read = await withTaskGroup(of: (Int, Result<[HostAccount], Error>).self) { group in
            for (n, h) in hosts.enumerated() where h.down == nil {
                group.addTask {
                    do {
                        do { return (n, .success(Accounts.read(try await h.read(refresh)))) } catch let e as RPCError where refresh && e.code == "runtime_timeout" {
                            return (n, .success(Accounts.read(try await h.read(false))))
                        }
                    } catch { return (n, .failure(error)) }
                }
            }
            return await group.reduce(into: [Int: Result<[HostAccount], Error>]()) { $0[$1.0] = $1.1 }
        }
        var found: [(host: String, accounts: [HostAccount])] = [], missing: [AccountsMissing] = []
        for (n, h) in hosts.enumerated() {
            switch read[n] {
            case .success(let a) where a.isEmpty: missing.append(AccountsMissing(host: h.host, reason: L("No account signed in.")))
            case .success(let a): found.append((h.host, a))
            case .failure(let e): missing.append(AccountsMissing(host: h.host, reason: Accounts.reason(e)))
            case nil: missing.append(AccountsMissing(host: h.host, reason: h.down ?? L("Offline")))
            }
        }
        let cards = Accounts.cards(found, now: Double(Self.clock))
        log("usage: \(cards.count) accounts on \(found.count) of \(hosts.count) computers, \(refresh ? "refreshed" : "as kept") in \(Int(Date().timeIntervalSince(started) * 1000)) ms")
        return AccountsVM(accounts: cards, missing: missing)
    }
}
