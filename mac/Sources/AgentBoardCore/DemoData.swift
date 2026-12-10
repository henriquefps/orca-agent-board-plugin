import Foundation

// Invented Orca answers: two machines ("Local", "Build server"), three projects. Used by the tests and by
// the app's demo mode (`AGENTBOARD_DEMO=1`), which makes screenshots without anyone's real data.

private let MIN: Int64 = 60_000
private func json(_ s: String) -> JSON { JSON.parse(Data(s.utf8))! }

private let replies: [String: String] = [
    "Checkout redesign": "I split the checkout into three steps and the payment step is in progress on the build server.",
    "Rotate the signing keys": "Which key store should the new keys go to: the shared vault or the per-service one?",
    "Payment step": "Blocked: the sandbox payment provider needs a webhook secret I do not have.",
    "Cart totals": "Recomputing totals with tax rounding per line item; 14 of 20 cases done.",
    "Fix flaky tests": "The retry helper still times out on the slow runner; I stopped after three attempts.",
]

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
      {"id":"repo-notes","path":"/home/dev/notes","displayName":"notes","gitRemoteIdentity":null}]}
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
       "displayName":"main","lastActivityAt":\(NOW - 900 * MIN),"agents":[]}]}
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
       "agents":[\(chat("c-flaky", title: "Fix flaky tests", updated: NOW - 60 * MIN, extra: #","mainAgent":{"outcome":"failure"}"#))]}]}
    """)
    let data = [
        CliHostData(host: hosts[0], ps: localPs, repos: reposFromCli(host: "Local", localRepos)),
        CliHostData(host: hosts[1], ps: buildPs, repos: reposFromCli(host: "Build server", buildRepos)),
    ]
    var snap = snapshotFromCli(data)
    snap.at = now
    return snap
}

