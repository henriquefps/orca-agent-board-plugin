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
    "Cart totals": "Recomputing totals with tax rounding per line item; 14 of 20 cases done.",
    "Fix flaky tests": "The retry helper still times out on the slow runner; I stopped after three attempts.",
    "Compare three hosting plans": "The middle plan wins on egress; the cheapest one has no backups below the paid tier.",
    "Summarise this week's changelog": "Reading the changelog entries since Monday; six of eleven done.",
    "Approve the 2.4 release notes": "The draft is ready. Should the breaking change to the export format go first or last?",
]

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
    let NOW = now
    let environments = json(#"{"environments":[{"id":"env-1","name":"Build server"}]}"#)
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
       "branch":"refs/heads/cart","displayName":"cart-totals","unread":true,"lastActivityAt":\(NOW - 20 * MIN),
       "parent":{"selector":"identity:wt2:local:shop-main"},
       "agents":[\(chat("c-cart", state: "working", title: "Cart totals", updated: NOW - 20 * MIN))]},
      {"worktreeId":"repo-pay::/home/dev/code/payments-api","repoId":"repo-pay","repo":"payments-api","identity":{"key":"wt2:local:pay-main"},
       "address":{"environment":"local","worktree":"identity:wt2:local:pay-main"},"path":"/home/dev/code/payments-api",
       "branch":"refs/heads/main","displayName":"key-rotation","lastActivityAt":\(NOW - 2 * MIN),
       "agents":[\(chat("c-keys", state: "waiting", title: "Rotate the signing keys", updated: NOW - 2 * MIN))]},
      {"worktreeId":"repo-notes::/home/dev/notes","repoId":"repo-notes","repo":"notes","identity":{"key":"wt2:local:notes"},
       "address":{"environment":"local","worktree":"identity:wt2:local:notes"},"path":"/home/dev/notes","branch":"refs/heads/main",
       "displayName":"main","lastActivityAt":\(NOW - 900 * MIN),"agents":[]},
      {"worktreeId":"repo-shop::/home/dev/wt/old-search","repoId":"repo-shop","repo":"web-shop","identity":{"key":"wt2:local:shop-search"},
       "address":{"environment":"local","worktree":"identity:wt2:local:shop-search"},"path":"/home/dev/wt/old-search",
       "branch":"refs/heads/search","displayName":"search-rewrite","lastActivityAt":\(NOW - 12 * DAY),
       "agents":[\(chat("c-search", title: "Rewrite product search", updated: NOW - 12 * DAY))]},
      {"worktreeId":"repo-pay::/home/dev/wt/refunds","repoId":"repo-pay","repo":"payments-api","identity":{"key":"wt2:local:pay-refunds"},
       "address":{"environment":"local","worktree":"identity:wt2:local:pay-refunds"},"path":"/home/dev/wt/refunds",
       "branch":"refs/heads/refunds","displayName":"refund-flow","lastActivityAt":\(NOW - 9 * DAY),
       "agents":[\(chat("c-refunds", title: "Refund flow", updated: NOW - 9 * DAY))]},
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
       "displayName":"payment-step","lastActivityAt":\(NOW - 10 * MIN),
       "parent":{"environment":{"name":"local"},"selector":"identity:wt2:local:shop-main"},
       "agents":[\(chat("c-pay", state: "blocked", title: "Payment step", updated: NOW - 10 * MIN))]},
      {"worktreeId":"repo-b-pay::/srv/work/flaky","repoId":"repo-b-pay","repo":"payments-api","identity":{"key":"wt2:local:b-flaky"},
       "address":{"environment":"env-1","worktree":"identity:wt2:local:b-flaky"},"path":"/srv/work/flaky","branch":"refs/heads/flaky",
       "displayName":"flaky-tests","lastActivityAt":\(NOW - 60 * MIN),
       "agents":[\(chat("c-flaky", title: "Fix flaky tests", updated: NOW - 60 * MIN, extra: #","mainAgent":{"outcome":"failure"}"#))]},
      {"workspaceKind":"folder-workspace","worktreeId":"folder:bot-release","repoId":"folder-workspace:build-bots","repo":"Bots",
       "bot":"Release Watcher","botHome":true,"address":{"environment":"env-1","worktree":"folder:bot-release"},
       "path":"/srv/.orca/bots/release-watcher","branch":"","displayName":"Release Watcher","lastActivityAt":\(NOW - 15 * MIN),
       "agents":[\(botChat("b-rel-home", bot: "Release Watcher", title: "Home", updated: NOW - 500 * MIN)),
                 \(botChat("b-rel-notes", bot: "Release Watcher", state: "waiting", title: "Approve the 2.4 release notes", updated: NOW - 15 * MIN))]}]}
    """)
    let data = [
        CliHostData(host: hosts[0], ps: localPs, repos: reposFromCli(host: "Local", localRepos)),
        CliHostData(host: hosts[1], ps: buildPs, repos: reposFromCli(host: "Build server", buildRepos)),
    ]
    var snap = snapshotFromCli(data)
    snap.at = now
    return snap
}

