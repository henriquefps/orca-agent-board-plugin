import Foundation

// Invented Orca answers: two machines ("Local", "Build server"), three projects, and a bot's home workspace on
// each machine (Orca's "Bots" project: `botHome`, `bot`, chats titled in `activity.title`). Used by the tests and by
// the app's demo mode (`AGENTBOARD_DEMO=1`), which makes screenshots without anyone's real data.

private let MIN: Int64 = 60_000
private let DAY: Int64 = 1_440 * MIN
private func json(_ s: String) -> JSON { JSON.parse(Data(s.utf8))! }

private let replies: [String: String] = [
    "Checkout redesign": "I split the checkout into three steps and the payment step is in progress on the build server.",
    "Rotate the signing keys": "Which key store should the new keys go to: the shared vault or the per-service one?",
    "Payment step": "Blocked: the sandbox payment provider needs a webhook secret I do not have.",
    "Launch room": "The launch checklist is drafted; I can post it to the group when you say.",
    "Cart totals": "Recomputing totals with tax rounding per line item; 14 of 20 cases done.",
    "Fix flaky tests": "The retry helper still times out on the slow runner; I stopped after three attempts.",
    "Compare three hosting plans": "The middle plan wins on egress; the cheapest one has no backups below the paid tier.",
    "Summarise this week's changelog": "Reading the changelog entries since Monday; six of eleven done.",
    "Promo banner": "The banner ships behind the promo flag; both PRs are merged.",
    "Webhook retries": "Retries now back off exponentially; merged after review.",
    "Coupon codes": "Coupon codes validate on the server; the PR is merged.",
    "Audit log export": "The export format is ready; should the log include failed sign-ins too?",
    "Verify the nightly backups": "Restoring last night's backup into a scratch database; 3 of 5 checks done.",
    "Approve the 2.4 release notes": "The draft is ready. Should the breaking change to the export format go first or last?",
    "Search filters": "Brand and price filters are in, with tests; PR #61 is open for your review.",
    "Checkout copy, shorter variant": "Same checkout plan with half the words on each step; the copy is in the PR description.",
    "Price check for the promo": "Competitors list the bundle 8 to 12% lower; the summary is in the Researcher's notes.",
]

/// The demo Researcher bot's picture (invented: a ring on a blue-green gradient), as `bots.avatar.read` returns it.
public let DEMO_AVATAR_PNG = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAYAAACqaXHeAAADcElEQVR42uWa11PbQBCH9efYYIwxxkAIIYSQP4z03nsjhRTTO6aYXlJIIb33Xl8yk7eN7laeyUSSI2nvjGf24fcmzHyf7du9XRvrmn5CY9MPaFz/HbPhG6wV2fgVs+kLNGwW+QwNWz7JrNn6EbPtg0z99vdQv0PkHdTvfCuzetcbzO7XMnV7XkHdXpGXULfvBawS2f8cc+AZ1IocfAq1h0SewMrDjzFHHmGOPoQakWMPoOa4yH1YceIe5uRdmepTdzCnl6C6eQmqmm9D1ZlbmLM3oVLk3A3M+UWobFkEgzN8suW6KYAxfPLCNUsAU3gUwBg+efEqGJzhK6QAxvAVl65YApjCowDG8BWXF8DgDJ9ISQF84ROpeVMAY/hE6xwK4AovBXCGL2+btQQwhUcBjOHL22dQQL7gf/0GT8kXvBSgG94rtFt0wsc7pk0BBQyfjS74eKcUoB5eFbhNhGL4eOeUKWAZ4N0OPC9/qxI+3jWJAvIB7/e0zylBEbwUkI/vfNBS5ypAEXxZ94QloADhswee2+uqgEcBBQyfPfBcJRDhy3rGUQC1ydEJnz3wnP4HFV4K0NHh6Wpv7QJo8LHejClAQ3vrBd5W4z00OY6fAgJ8rE8KoF1s/NR5AU+p807PU+BjfWOmAOKtzg+80zvvWONz1HlHAQHhY/2jYFCvtE4CgsJ7qfM2AQT4UimAeJ+3XWVzHHheBeRqcpwEBIUvHRixBBCGGY4CArS3Xpucf5+lwKMA4iTHzzDDlwCXJscmgABfOjgMBnWMZRPwnzpPgXcWEBw+KgUQZ3iuUxyfvb2X9tbpeQp8dChtCiAOMIOOsfy+8+KwcxMQFD6algLo01ubAE0zPNXw0fQQGCpG147jK83wIlT4kuFBSwBxbq97huf2+lR4FKBoaaFrhqcTvmRkwBKgaGOjeoanGx4FKFxXBW1v/cBLAYrgS0b7wVC9q/PS6fmp8zrhI1KAhkWlrsWIavjIWJ8pQOOWVhm4wu/83/CRjBSgd0VdyPCRTC8Y+dzPe4VW0eF5gS8e77EELNOPE6jDDCo8CmAMXzzRjQK4wksBnOGLJrssAUzhUQBj+KKpTlMAY/iiaVMAZ/jwdIcpgDF8eKbdEsAUHgUwhg/PtoHBGT4kBTCGD821WgKYwqMAxvCh+ZQpgDF8aCEFfwAKxcLCFYp7nwAAAABJRU5ErkJggg==")!

/// A bot chat as `worktree ps` reports it: the bot's name in `conversationName`, the chat's own title in `activity.title`.
private func botChat(_ id: String, bot: String, state: String = "done", title: String, updated: Int64, unread: Bool = false) -> String {
    """
    {"paneKey":"structured-agent-session-\(id):leaf-\(id)","address":"orca_session_id:\(id)","orcaSessionId":"\(id)",
     "agentType":"claude","state":"\(state)","conversationName":"\(bot)","lastAssistantMessage":"\(replies[title] ?? "Nothing new today; I will look again tomorrow morning.")","updatedAt":\(updated),"children":[],
     "interrupted":false,"activity":{"unread":\(unread),"title":"\(title)"}}
    """
}

private func chat(_ id: String, state: String = "done", title: String, updated: Int64, extra: String = "") -> String {
    """
    {"paneKey":"structured-agent-session-\(id):leaf-\(id)","address":"orca_session_id:\(id)","orcaSessionId":"\(id)",
     "agentType":"claude","state":"\(state)","conversationName":"\(title)","lastAssistantMessage":"\(replies[title] ?? "Finished the change; the tests pass and the branch is ready for your review.")","updatedAt":\(updated),"children":[],
     "interrupted":false,"activity":{"unread":false}\(extra)}
    """
}

/// Two hosts, three projects, a parent with children on both hosts (invented data).
public func demoSnapshot(now: Int64) -> BoardSnapshot {
    var snap = snapshotFromCli(demoHostData(now: now))
    snap.at = now
    return snap
}

/// What each demo host answered, before the snapshot is built (the health demo scripts outages on top of it).
public func demoHostData(now: Int64, third: Bool = false) -> [CliHostData] {
    let NOW = now
    let environments = json(third ? #"{"environments":[{"id":"env-1","name":"Build server"},{"id":"env-2","name":"Home server"}]}"#
                                  : #"{"environments":[{"id":"env-1","name":"Build server"}]}"#)
    let hosts = hostsFromEnvironments(environments)
    let localRepos = json("""
    {"repos":[
      {"id":"repo-shop","path":"/home/dev/code/web-shop","displayName":"web-shop","gitRemoteIdentity":{"canonicalKey":"github.com/acme/web-shop"}},
      {"id":"repo-pay","path":"/home/dev/code/payments-api","displayName":"Payments API","gitRemoteIdentity":{"canonicalKey":"github.com/acme/payments-api"}},
      {"id":"repo-notes","path":"/home/dev/notes","displayName":"notes","gitRemoteIdentity":null},
      {"id":"repo-legacy","path":"/home/dev/code/legacy-importer","displayName":"Legacy importer","gitRemoteIdentity":{"canonicalKey":"github.com/acme/legacy-importer"}}]}
    """)
    let buildRepos = json("""
    {"repos":[
      {"id":"repo-b-shop","path":"/srv/work/web-shop","displayName":"Storefront","gitRemoteIdentity":{"canonicalKey":"github.com/acme/web-shop"}},
      {"id":"repo-b-pay","path":"/srv/work/payments-api","displayName":"payments-api","gitRemoteIdentity":{"canonicalKey":"github.com/acme/payments-api"}}]}
    """)
    let localPs = json("""
    {"worktrees":[
      {"worktreeId":"repo-shop::/home/dev/code/web-shop","repoId":"repo-shop","repo":"web-shop","identity":{"key":"wt2:local:shop-main"},
       "address":{"environment":"local","worktree":"identity:wt2:local:shop-main"},"path":"/home/dev/code/web-shop",
       "branch":"refs/heads/main","displayName":"main","isMainWorktree":true,"isPinned":true,"workspaceStatus":"in-review","linkedItems":[{"type":"pr","number":42,"url":"https://github.com/acme/web-shop/pull/42"}],"lastActivityAt":\(NOW - 4 * MIN),
       "agents":[\(chat("c-main-new", title: "Checkout redesign", updated: NOW - 4 * MIN)),
                 \(chat("c-main-old", title: "Old cleanup", updated: NOW - 300 * MIN))]},
      {"worktreeId":"repo-shop::/home/dev/code/web-shop-cart","repoId":"repo-shop","repo":"web-shop","identity":{"key":"wt2:local:shop-cart"},
       "address":{"environment":"local","worktree":"identity:wt2:local:shop-cart"},"path":"/home/dev/wt/cart-totals",
       "branch":"refs/heads/cart","displayName":"cart-totals","unread":true,"linkedPR":{"number":57,"url":"https://github.com/acme/web-shop/pull/57"},"lastActivityAt":\(NOW - 20 * MIN),
       "parent":{"selector":"identity:wt2:local:shop-main"},
       "agents":[\(chat("c-cart", state: "working", title: "Cart totals", updated: NOW - 20 * MIN))]},
      {"worktreeId":"repo-shop::/home/dev/wt/search-filters","repoId":"repo-shop","repo":"web-shop","identity":{"key":"wt2:local:shop-filters"},
       "address":{"environment":"local","worktree":"identity:wt2:local:shop-filters"},"path":"/home/dev/wt/search-filters",
       "branch":"refs/heads/search-filters","displayName":"search-filters","linkedPR":{"number":61,"url":"https://github.com/acme/web-shop/pull/61"},"lastActivityAt":\(NOW - 45 * MIN),
       "agents":[\(chat("c-filters", title: "Search filters", updated: NOW - 45 * MIN)),
                 \(chat("c-checkout-copy", title: "Checkout copy, shorter variant", updated: NOW - 70 * MIN))]},
      {"worktreeId":"repo-shop::/home/dev/wt/price-check","repoId":"repo-shop","repo":"web-shop","identity":{"key":"wt2:local:shop-price"},
       "address":{"environment":"local","worktree":"identity:wt2:local:shop-price"},"path":"/home/dev/wt/price-check",
       "branch":"refs/heads/price-check","displayName":"price-check","lastActivityAt":\(NOW - 50 * MIN),
       "parent":{"selector":"folder:bot-researcher"},
       "agents":[\(chat("c-price", title: "Price check for the promo", updated: NOW - 50 * MIN))]},
      {"worktreeId":"repo-pay::/home/dev/code/payments-api","repoId":"repo-pay","repo":"payments-api","identity":{"key":"wt2:local:pay-main"},
       "address":{"environment":"local","worktree":"identity:wt2:local:pay-main"},"path":"/home/dev/code/payments-api",
       "branch":"refs/heads/main","displayName":"key-rotation","isMainWorktree":true,"lastActivityAt":\(NOW - 2 * MIN),
       "agents":[\(chat("c-keys", state: "waiting", title: "Rotate the signing keys", updated: NOW - 2 * MIN))]},
      {"worktreeId":"repo-notes::/home/dev/notes","repoId":"repo-notes","repo":"notes","identity":{"key":"wt2:local:notes"},
       "address":{"environment":"local","worktree":"identity:wt2:local:notes"},"path":"/home/dev/notes","branch":"refs/heads/main",
       "displayName":"main","lastActivityAt":\(NOW - 900 * MIN),"agents":[]},
      {"worktreeId":"repo-shop::/home/dev/wt/old-search","repoId":"repo-shop","repo":"web-shop","identity":{"key":"wt2:local:shop-search"},
       "address":{"environment":"local","worktree":"identity:wt2:local:shop-search"},"path":"/home/dev/wt/old-search",
       "branch":"refs/heads/search","displayName":"search-rewrite","linkedPR":{"number":49,"url":"https://github.com/acme/web-shop/pull/49"},"lastActivityAt":\(NOW - 12 * DAY),
       "agents":[\(chat("c-search", title: "Rewrite product search", updated: NOW - 12 * DAY))]},
      {"worktreeId":"repo-pay::/home/dev/wt/refunds","repoId":"repo-pay","repo":"payments-api","identity":{"key":"wt2:local:pay-refunds"},
       "address":{"environment":"local","worktree":"identity:wt2:local:pay-refunds"},"path":"/home/dev/wt/refunds",
       "branch":"refs/heads/refunds","displayName":"refund-flow","linkedPR":{"number":51,"url":"https://github.com/acme/payments-api/pull/51"},"lastActivityAt":\(NOW - 9 * DAY),
       "agents":[\(chat("c-refunds", title: "Refund flow", updated: NOW - 9 * DAY))]},
      {"worktreeId":"repo-shop::/home/dev/wt/promo-banner","repoId":"repo-shop","repo":"web-shop","identity":{"key":"wt2:local:shop-promo"},
       "address":{"environment":"local","worktree":"identity:wt2:local:shop-promo"},"path":"/home/dev/wt/promo-banner",
       "branch":"refs/heads/promo","displayName":"promo-banner","lastActivityAt":\(NOW - 2 * DAY),
       "linkedItems":[{"type":"pr","number":47,"url":"https://github.com/acme/web-shop/pull/47"},{"type":"pr","number":48,"url":"https://github.com/acme/web-shop/pull/48"}],
       "agents":[\(chat("c-promo", title: "Promo banner", updated: NOW - 2 * DAY))]},
      {"worktreeId":"repo-legacy::/home/dev/code/legacy-importer","repoId":"repo-legacy","repo":"legacy-importer","identity":{"key":"wt2:local:legacy"},
       "address":{"environment":"local","worktree":"identity:wt2:local:legacy"},"path":"/home/dev/code/legacy-importer",
       "branch":"refs/heads/main","displayName":"main","lastActivityAt":\(NOW - 40 * DAY),
       "agents":[\(chat("c-legacy", title: "Port the CSV importer", updated: NOW - 40 * DAY))]},
      {"workspaceKind":"folder-workspace","worktreeId":"folder:bot-researcher","repoId":"folder-workspace:local-bots","repo":"Bots",
       "bot":"Researcher","botHome":true,"address":{"environment":"local","worktree":"folder:bot-researcher"},
       "path":"/home/dev/.orca/bots/researcher","branch":"","displayName":"Researcher","lastActivityAt":\(NOW - 6 * MIN),
       "agents":[\(botChat("b-res-home", bot: "Researcher", title: "Home", updated: NOW - 240 * MIN)),
                 \(botChat("b-res-plans", bot: "Researcher", title: "Compare three hosting plans", updated: NOW - 35 * MIN, unread: true)),
                 \(botChat("b-res-log", bot: "Researcher", state: "working", title: "Summarise this week's changelog", updated: NOW - 6 * MIN)),
                 \(botChat("b-res-survey", bot: "Researcher", title: "Draft the onboarding survey", updated: NOW - 90 * MIN)),
                 \(botChat("b-res-limits", bot: "Researcher", title: "Check the API rate limits", updated: NOW - 150 * MIN)),
                 \(botChat("b-res-faq", bot: "Researcher", title: "Translate the FAQ", updated: NOW - 400 * MIN))]}]}
    """)
    let buildPs = json("""
    {"worktrees":[
      {"worktreeId":"repo-b-shop::/srv/work/payment-step","repoId":"repo-b-shop","repo":"web-shop","identity":{"key":"wt2:local:b-pay"},
       "address":{"environment":"env-1","worktree":"identity:wt2:local:b-pay"},"path":"/srv/work/payment-step","branch":"refs/heads/payment",
       "displayName":"payment-step","linkedPR":{"number":58,"url":"https://github.com/acme/web-shop/pull/58"},"lastActivityAt":\(NOW - 10 * MIN),
       "parent":{"environment":{"name":"local"},"selector":"identity:wt2:local:shop-main"},
       "agents":[\(chat("c-pay", state: "blocked", title: "Payment step", updated: NOW - 10 * MIN))]},
      {"worktreeId":"repo-b-pay::/srv/work/flaky","repoId":"repo-b-pay","repo":"payments-api","identity":{"key":"wt2:local:b-flaky"},
       "address":{"environment":"env-1","worktree":"identity:wt2:local:b-flaky"},"path":"/srv/work/flaky","branch":"refs/heads/flaky",
       "displayName":"flaky-tests","linkedPR":{"number":55,"url":"https://github.com/acme/payments-api/pull/55"},"lastActivityAt":\(NOW - 60 * MIN),
       "agents":[\(chat("c-flaky", title: "Fix flaky tests", updated: NOW - 60 * MIN, extra: #","mainAgent":{"outcome":"failure"}"#))]},
      {"worktreeId":"repo-b-pay::/srv/work/webhook-retries","repoId":"repo-b-pay","repo":"payments-api","identity":{"key":"wt2:local:b-hooks"},
       "address":{"environment":"env-1","worktree":"identity:wt2:local:b-hooks"},"path":"/srv/work/webhook-retries","branch":"refs/heads/hooks",
       "displayName":"webhook-retries","linkedPR":{"number":60,"url":"https://github.com/acme/payments-api/pull/60"},"lastActivityAt":\(NOW - 1 * DAY),
       "agents":[\(chat("c-hooks", title: "Webhook retries", updated: NOW - 1 * DAY))]},
      {"worktreeId":"repo-b-shop::/srv/work/coupon-codes","repoId":"repo-b-shop","repo":"web-shop","identity":{"key":"wt2:local:b-coupons"},
       "address":{"environment":"env-1","worktree":"identity:wt2:local:b-coupons"},"path":"/srv/work/coupon-codes","branch":"refs/heads/coupons",
       "displayName":"coupon-codes","linkedPR":{"number":53,"url":"https://github.com/acme/web-shop/pull/53"},"lastActivityAt":\(NOW - 3 * DAY),
       "agents":[\(chat("c-coupons", title: "Coupon codes", updated: NOW - 3 * DAY))]},
      {"workspaceKind":"folder-workspace","worktreeId":"folder:bot-release","repoId":"folder-workspace:build-bots","repo":"Bots",
       "bot":"Release Watcher","botHome":true,"address":{"environment":"env-1","worktree":"folder:bot-release"},
       "path":"/srv/.orca/bots/release-watcher","branch":"","displayName":"Release Watcher","lastActivityAt":\(NOW - 15 * MIN),
       "agents":[\(botChat("b-rel-home", bot: "Release Watcher", title: "Home", updated: NOW - 500 * MIN)),
                 \(botChat("b-rel-notes", bot: "Release Watcher", state: "waiting", title: "Approve the 2.4 release notes", updated: NOW - 15 * MIN)),
                 \(botChat("bot-group-member-demo", bot: "Release Watcher", title: "Launch room", updated: NOW - 20 * MIN, unread: true))]}]}
    """)
    // What OrcaLink adds: each host's bots (Home Chat, picture) and the forked chat ("Checkout copy" from "Checkout redesign").
    var out = [
        CliHostData(host: hosts[0], ps: localPs, repos: reposFromCli(host: "Local", localRepos),
                    bots: [BotInfo(id: "bot-res", name: "Researcher", folderWorkspaceId: "bot-researcher", avatar: "upload:3",
                                   homeSessionId: "b-res-home", png: DEMO_AVATAR_PNG)],
                    forks: ["c-checkout-copy": "c-main-new"]),
        CliHostData(host: hosts[1], ps: buildPs, repos: reposFromCli(host: "Build server", buildRepos),
                    bots: [BotInfo(id: "bot-rel", name: "Release Watcher", folderWorkspaceId: "bot-release", avatar: "mascot:A1", avatarColor: "#1f2126",
                                   homeSessionId: "b-rel-home")]),
    ]
    if third {
        let homeRepos = json("""
        {"repos":[{"id":"repo-h-notes","path":"/srv/home/notes","displayName":"notes","gitRemoteIdentity":null},
                  {"id":"repo-h-pay","path":"/srv/home/payments-api","displayName":"payments-api","gitRemoteIdentity":{"canonicalKey":"github.com/acme/payments-api"}}]}
        """)
        let homePs = json("""
        {"worktrees":[
          {"worktreeId":"repo-h-pay::/srv/home/audit-log","repoId":"repo-h-pay","repo":"payments-api","identity":{"key":"wt2:local:h-audit"},
           "address":{"environment":"env-2","worktree":"identity:wt2:local:h-audit"},"path":"/srv/home/audit-log","branch":"refs/heads/audit",
           "displayName":"audit-log","lastActivityAt":\(NOW - 8 * MIN),
           "agents":[\(chat("c-audit", state: "waiting", title: "Audit log export", updated: NOW - 8 * MIN))]},
          {"worktreeId":"repo-h-notes::/srv/home/notes","repoId":"repo-h-notes","repo":"notes","identity":{"key":"wt2:local:h-notes"},
           "address":{"environment":"env-2","worktree":"identity:wt2:local:h-notes"},"path":"/srv/home/notes","branch":"refs/heads/main",
           "displayName":"backups","lastActivityAt":\(NOW - 25 * MIN),
           "agents":[\(chat("c-backup", state: "working", title: "Verify the nightly backups", updated: NOW - 25 * MIN))]}]}
        """)
        out.append(CliHostData(host: hosts[2], ps: homePs, repos: reposFromCli(host: "Home server", homeRepos)))
    }
    return out
}


/// What `gh` would say about the demo's pull requests: open, draft and merged ones, with every CI and review state.
public func demoPrStatuses() -> PrCache {
    var c = PrCache()
    let shop: [Int: PrStatus] = [
        42: PrStatus(number: 42, state: .open, ci: .passing, review: .approved),
        57: PrStatus(number: 57, state: .open, ci: .pending, review: .reviewRequired),
        61: PrStatus(number: 61, state: .open, ci: .passing, review: .reviewRequired),
        58: PrStatus(number: 58, state: .draft, ci: .none, review: .none),
        49: PrStatus(number: 49, state: .merged, ci: .passing), 47: PrStatus(number: 47, state: .merged),
        48: PrStatus(number: 48, state: .merged), 53: PrStatus(number: 53, state: .merged),
    ]
    let pay: [Int: PrStatus] = [
        55: PrStatus(number: 55, state: .open, ci: .failing, review: .changesRequested),
        51: PrStatus(number: 51, state: .merged), 60: PrStatus(number: 60, state: .merged),
    ]
    c.store(owner: "acme", name: "web-shop", asked: Array(shop.keys), answer: shop, at: 0)
    c.store(owner: "acme", name: "payments-api", asked: Array(pay.keys), answer: pay, at: 0)
    return c
}

/// The demo's uncommitted check: refund-flow has changes (so it is not offered), coupon-codes' host cannot be
/// reached, the other merged worktrees are clean.
public func demoDirtyStates(_ snap: BoardSnapshot) -> [String: DirtyState] {
    var out: [String: DirtyState] = [:]
    for w in snap.workspaces {
        switch w.name {
        case "refund-flow": out[w.id] = .dirty(2)
        case "coupon-codes": out[w.id] = .unknown(L("can't reach %@ over SSH", w.host))
        default: out[w.id] = .clean
        }
    }
    return out
}

// MARK: Runs

/// `2026-12-11T14:07:11.000Z`, as Orca writes `completed_at`.
func isoTime(_ ms: Int64) -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
}

/// `2026-12-11 13:58:54`, as Orca writes `created_at` of tasks.
func sqlTime(_ ms: Int64) -> String {
    isoTime(ms).replacingOccurrences(of: "T", with: " ").prefix(19).description
}

/// A `worker-list --full` row with its projection, as the host that runs the worker reports it.
private func workerRow(_ id: String, task: String, run: String, ws: String, session: String, state: String, outcome: String,
                       liveness: String, model: String = "claude-opus-5-5", coordinatedFrom: String? = nil) -> String {
    let status = outcome == "in_progress" ? "dispatched" : outcome == "succeeded" ? "completed" : "failed"
    return """
    {"dispatchId":"\(id)","taskId":"\(task)","runId":"\(run)","workerState":"\(state)","dispatchStatus":"\(status)",
     "agentTerminalHandle":"structworker_\(session)","terminalState":"retained","coordinatedFrom":\(coordinatedFrom.map { "\"\($0)\"" } ?? "null"),
     "resource":{"worktreeId":"\(ws)","endpointIncarnation":"structured:\(session)","ownerDispatchId":"\(id)"},
     "projection":{"id":"\(id)","dispatchId":"\(id)","taskId":"\(task)","runId":"\(run)","role":"worker","provider":{"id":"claude","model":"\(model)"},
       "host":{"kind":"local","id":"local"},"workspace":{"id":"\(ws)","kind":"folder_or_worktree"},
       "stage":{"worker":"\(state)","dispatch":"\(status)"},"outcome":"\(outcome)","liveness":{"verdict":"\(liveness)"},
       "attention":{"categories":[],"requiresAction":false}}}
    """
}

/// A row the coordinating host lists for a worker that runs on a paired server: states only.
private func observedRow(_ id: String, task: String, run: String, server: String, state: String, status: String) -> String {
    """
    {"dispatchId":"\(id)","taskId":"\(task)","runId":"\(run)","workerState":"\(state)","dispatchStatus":"\(status)",
     "agentTerminalHandle":null,"terminalState":null,"resource":null,"server":{"environmentId":"env-1","name":"\(server)","asOf":"2026-12-11T15:01:56Z"}}
    """
}

private func taskRow(_ id: String, run: String, title: String, status: String, created: Int64, completed: Int64? = nil,
                     outcome: String? = nil, subject: String = "") -> String {
    let result = outcome.map { o -> String in
        let inner = #"{"provenance":"worker_report","outcome":"\#(o)","subject":"\#(subject)"}"#
        return "\"" + inner.replacingOccurrences(of: "\"", with: "\\\"") + "\""
    } ?? "null"
    return """
    {"id":"\(id)","run_id":"\(run)","task_title":"\(title)","display_name":"\(title)","spec":"# \(title)\\n\\nInvented demo task.","status":"\(status)",
     "deps":"[]","result":\(result),"created_at":"\(sqlTime(created))","completed_at":\(completed.map { "\"\(isoTime($0))\"" } ?? "null")}
    """
}

/// Three Runs over the demo workspaces, as `orca orchestration … --json --full` answers them on each host: a busy
/// Run coordinated from the "Checkout redesign" chat (a running worker, one that needs you on the build server, one
/// awaiting review, a failed one, a finished one), a Run on the build server with a decision gate and a pending
/// question, and an old Run that only "Show older" brings in. The build server also holds the mirror of the first
/// Run (`peer:` coordinator), whose rows give the workspaces of its workers there.
public func demoRuns(now: Int64) -> [RunsHostData] {
    let NOW = now
    let hosts = hostsFromEnvironments(json(#"{"environments":[{"id":"env-1","name":"Build server"}]}"#))
    let R1 = "run_d1a2b3c4d5e6", R2 = "run_b7c8d9e0f1a2", R3 = "run_0a1b2c3d4e5f", MIRROR = "run_9e8d7c6b5a40"
    let localRuns = json("""
    {"runs":[
      {"id":"\(R1)","objective":"Spring release: checkout in three steps, search filters and the flaky payment tests","coordinator_handle":null,"created_at":"\(isoTime(NOW - 2 * DAY - 120 * MIN))"},
      {"id":"run_unbound","objective":"Mail from terminals in no Run","coordinator_handle":null,"created_at":"\(isoTime(NOW - 5 * DAY))"},
      {"id":"\(R3)","objective":"Port the CSV importer to the new pipeline","coordinator_handle":null,"created_at":"\(isoTime(NOW - 40 * DAY - 90 * MIN))"}]}
    """)
    let localWorkers = json("""
    {"workers":[
      \(workerRow("ctx_cart01", task: "task_cart01", run: R1, ws: "repo-shop::/home/dev/code/web-shop-cart", session: "c-cart", state: "ready", outcome: "in_progress", liveness: "live")),
      \(observedRow("ctx_pay001", task: "task_pay001", run: R1, server: "Build server", state: "ready", status: "dispatched")),
      \(workerRow("ctx_filt01", task: "task_filt01", run: R1, ws: "repo-shop::/home/dev/wt/search-filters", session: "c-filters", state: "succeeded", outcome: "succeeded", liveness: "exited", model: "claude-sonnet-5-5")),
      \(observedRow("ctx_flak01", task: "task_flak01", run: R1, server: "Build server", state: "failed", status: "failed")),
      \(workerRow("ctx_prom01", task: "task_prom01", run: R1, ws: "repo-shop::/home/dev/wt/promo-banner", session: "c-promo", state: "succeeded", outcome: "succeeded", liveness: "exited", model: "claude-sonnet-5-5"))]}
    """)
    let localTasks: [String: JSON] = [
        R1: json("""
        {"runId":"\(R1)","tasks":[
          \(taskRow("task_prom01", run: R1, title: "Promo banner behind the promo flag", status: "completed", created: NOW - 2 * DAY - 90 * MIN, completed: NOW - 2 * DAY, outcome: "succeeded", subject: "Promo banner: PRs #47 and #48 merged")),
          \(taskRow("task_flak01", run: R1, title: "Fix the flaky payment tests", status: "failed", created: NOW - 180 * MIN, completed: NOW - 60 * MIN)),
          \(taskRow("task_filt01", run: R1, title: "Search filters on the product list", status: "completed", created: NOW - 150 * MIN, completed: NOW - 45 * MIN, outcome: "succeeded", subject: "Search filters: PR #61 open")),
          \(taskRow("task_pay001", run: R1, title: "Payment step against the sandbox provider", status: "dispatched", created: NOW - 90 * MIN)),
          \(taskRow("task_cart01", run: R1, title: "Cart totals with tax rounding per line", status: "dispatched", created: NOW - 40 * MIN))]}
        """),
        R3: json("""
        {"runId":"\(R3)","tasks":[\(taskRow("task_csv001", run: R3, title: "Port the CSV importer", status: "completed", created: NOW - 40 * DAY - 60 * MIN, completed: NOW - 40 * DAY, outcome: "succeeded"))]}
        """),
        "run_unbound": json(#"{"runId":"run_unbound","tasks":[]}"#),
    ]
    let buildRuns = json("""
    {"runs":[
      {"id":"\(MIRROR)","objective":"Coordinated from Mac Mini","coordinator_handle":"peer:peerconv_demo01","created_at":"\(isoTime(NOW - 180 * MIN))"},
      {"id":"\(R2)","objective":"Payments API: webhook retries with backoff, and retiring the v1 payload","coordinator_handle":"term_7d1c0e2a-demo","created_at":"\(isoTime(NOW - DAY - 200 * MIN))"}]}
    """)
    let buildWorkers = json("""
    {"workers":[
      \(workerRow("ctx_docs01", task: "task_docs01", run: R2, ws: "repo-b-pay::/srv/work/retry-docs", session: "c-docs", state: "ready", outcome: "in_progress", liveness: "live")),
      \(workerRow("ctx_pay001", task: "task_pay001", run: MIRROR, ws: "repo-b-shop::/srv/work/payment-step", session: "c-pay", state: "ready", outcome: "in_progress", liveness: "live", coordinatedFrom: "Mac Mini")),
      \(workerRow("ctx_flak01", task: "task_flak01", run: MIRROR, ws: "repo-b-pay::/srv/work/flaky", session: "c-flaky", state: "failed", outcome: "failed", liveness: "exited", coordinatedFrom: "Mac Mini")),
      \(workerRow("ctx_hook01", task: "task_hook01", run: R2, ws: "repo-b-pay::/srv/work/webhook-retries", session: "c-hooks", state: "succeeded", outcome: "succeeded", liveness: "exited"))]}
    """)
    let buildTasks: [String: JSON] = [
        R2: json("""
        {"runId":"\(R2)","tasks":[
          \(taskRow("task_hook01", run: R2, title: "Webhook retries with exponential backoff", status: "completed", created: NOW - DAY - 180 * MIN, completed: NOW - DAY, outcome: "succeeded", subject: "Webhook retries: PR #60 merged")),
          \(taskRow("task_v1pay1", run: R2, title: "Retire the v1 webhook payload", status: "blocked", created: NOW - 300 * MIN)),
          \(taskRow("task_docs01", run: R2, title: "Document the retry policy for integrators", status: "dispatched", created: NOW - 70 * MIN))]}
        """),
    ]
    let buildGates = json(#"{"gates":[{"id":"gate_v1pay1","taskId":"task_v1pay1","status":"pending","question":"Drop the v1 payload now, or keep it for one more release?"}],"runId":"\#(R2)"}"#)
    let buildInbox = json("""
    {"messages":[
      {"id":"msg_q1","type":"question","from":"dispatch:ctx_docs01","to":"run:\(R2)","subject":"Question","handled":false,
       "payload":{"taskId":"task_docs01","dispatchId":"ctx_docs01","question":"Should the docs still show the v1 payload, or only v2?"}},
      {"id":"msg_d1","type":"worker_done","from":"structworker_c-hooks","to":"run:\(R2)","subject":"Webhook retries: PR #60 merged","handled":true,
       "payload":{"taskId":"task_hook01","dispatchId":"ctx_hook01"}}]}
    """)
    let coordinator = json(#"{"dispatch":{"id":"ctx_cart01","run_id":"\#(R1)","task_id":"task_cart01","creator_handle":null,"creator_orca_session_id":"c-main-new"}}"#)

    let local = hosts[0], build = hosts[1]
    var a = RunsHostData(host: local, runs: runsFromCli(host: local.label, env: local.env, localRuns),
                         dispatches: dispatchesFromCli(host: local.label, localWorkers))
    a.tasks = localTasks.mapValues(tasksFromCli)
    if let c = coordinatorFromDispatchShow(coordinator) { a.coordinators[R1] = c }
    var b = RunsHostData(host: build, runs: runsFromCli(host: build.label, env: build.env, buildRuns),
                         dispatches: dispatchesFromCli(host: build.label, buildWorkers))
    b.tasks = buildTasks.mapValues(tasksFromCli)
    b.gates[R2] = gatesFromCli(buildGates)
    b.questions[R2] = questionsFromCli(buildInbox)
    return [a, b]
}

/// Suggested replies for the demo chats (invented), as Orca's composer would offer them.
public func demoSuggestions(now: Int64) -> SuggestionBook {
    var b = SuggestionBook()
    let texts = [
        "c-main-new": "Looks good. Open the PR and ask for a review from the payments team",
        "c-filters": "Merge it, then start on the sort order",
        "c-keys": "Yes, rotate them now and update the deploy secrets",
        "bot-group-member-demo": "Post it to the group",
        "b-res-plans": "Go with the middle plan and draft the migration steps",
    ]
    for (sid, t) in texts.sorted(by: { $0.key < $1.key }) { b.apply(sid, .set(id: "demo-\(sid)", text: t), now: now) }
    return b
}

/// The demo profiles (fixed ids, so screenshots can pick one): Storefront is in two of them.
public func demoProfiles() -> [BoardProfile] {
    [BoardProfile(id: "demo-personal", name: "Personal", members: ["\(LOCAL_HOST):/home/dev/notes", profileBotKey("Researcher")]),
     BoardProfile(id: "demo-client", name: "Client work",
                  members: ["github.com/acme/web-shop", "github.com/acme/payments-api", profileBotKey("Release Watcher")]),
     BoardProfile(id: "demo-side", name: "Side business", members: ["github.com/acme/web-shop", "github.com/acme/legacy-importer"])]
}
