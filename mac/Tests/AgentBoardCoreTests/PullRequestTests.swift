import Foundation
import Testing
@testable import AgentBoardCore

// Recorded `gh api graphql` answers (December 2026, owner and repository names changed). gh prints the body on
// stdout and exits 1 when GitHub reports any error, even next to data.
enum GhFixtures {
    /// Two merged PRs and one that does not exist (null, with a NOT_FOUND error).
    static let mergedAndMissing = #"{"data":{"repository":{"p53":{"number":53,"state":"MERGED","isDraft":false,"reviewDecision":null,"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"SUCCESS"}}}]}},"p54":{"number":54,"state":"MERGED","isDraft":false,"reviewDecision":null,"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"SUCCESS"}}}]}},"p9999":null}},"errors":[{"type":"NOT_FOUND","path":["repository","p9999"],"locations":[{"line":1,"column":338}],"message":"Could not resolve to a PullRequest with the number of 9999."}]}"#
    /// A draft with no checks at all.
    static let draftNoChecks = #"{"data":{"repository":{"p6":{"number":6,"state":"OPEN","isDraft":true,"reviewDecision":null,"commits":{"nodes":[{"commit":{"statusCheckRollup":null}}]}}}}}"#
    /// A repository the account cannot see.
    static let noRepo = #"{"data":{"repository":null},"errors":[{"type":"NOT_FOUND","path":["repository"],"locations":[{"line":1,"column":9}],"message":"Could not resolve to a Repository with the name 'acme/nope'."}]}"#
    /// Open PRs in every CI and review state (the recorded shape, with the states GitHub uses).
    static let openStates = #"{"data":{"repository":{"p1":{"number":1,"state":"OPEN","isDraft":false,"reviewDecision":"APPROVED","commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"SUCCESS"}}}]}},"p2":{"number":2,"state":"OPEN","isDraft":false,"reviewDecision":"CHANGES_REQUESTED","commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"FAILURE"}}}]}},"p3":{"number":3,"state":"OPEN","isDraft":false,"reviewDecision":"REVIEW_REQUIRED","commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"PENDING"}}}]}},"p4":{"number":4,"state":"CLOSED","isDraft":false,"reviewDecision":null,"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"ERROR"}}}]}},"p5":{"number":5,"state":"OPEN","isDraft":false,"reviewDecision":null,"commits":{"nodes":[]}}}}}"#
}

@Suite struct PullRequestTests {
    @Test func refFromGitHubUrlsOnly() {
        #expect(PrRef(url: "https://github.com/Acme/Web-Shop/pull/42") == PrRef(owner: "Acme", name: "Web-Shop", number: 42))
        #expect(PrRef(url: "https://github.com/acme/web-shop/pull/42/files#diff")?.number == 42)
        #expect(PrRef(url: "https://github.com/Acme/Web-Shop/pull/42")?.key == "acme/web-shop#42", "cache key ignores case")
        #expect(PrRef(url: "https://gitlab.com/acme/web-shop/pull/42") == nil)
        #expect(PrRef(url: "https://github.com/acme/web-shop/issues/42") == nil)
        #expect(PrRef(url: "https://github.com/acme/web-shop/pull/abc") == nil)
        #expect(PrRef(url: "") == nil)
    }

    @Test func queryAsksEveryNumberOnceWithAliases() {
        let q = prQuery(owner: "acme", name: "web-\"shop", numbers: [7, 3, 7])
        #expect(q.hasPrefix(#"query { repository(owner: "acme", name: "web-\"shop") {"#))
        #expect(q.contains("p3: pullRequest(number: 3)") && q.contains("p7: pullRequest(number: 7)"))
        #expect(q.components(separatedBy: "pullRequest(").count == 3)
        #expect(q.contains("statusCheckRollup { state }") && q.contains("reviewDecision") && q.contains("isDraft"))
    }

    @Test func parsesMergedAndSkipsMissing() {
        let r = parsePrResponse(json(GhFixtures.mergedAndMissing))
        #expect(r.count == 2)
        #expect(r[53] == PrStatus(number: 53, state: .merged, ci: .passing, review: .none))
        #expect(r[9999] == nil)
    }

    /// The tasks' ledger dates a merge by GitHub, and takes a release once it is published, not its draft.
    @Test func readsWhenAPullRequestMergedAndTheReleases() {
        let merged = parsePrResponse(json(#"{"data":{"repository":{"p5":{"number":5,"state":"MERGED","mergedAt":"2026-12-13T12:00:00Z"}}}}"#))
        #expect(merged[5]?.mergedAt == 1_797_163_200_000)
        let gh = GitHubClient { _ in ShellResult(status: 0, stdout: #"{"data":{"repository":{"releases":{"nodes":[{"tagName":"v2","url":"u2","isDraft":true,"publishedAt":null},{"tagName":"v1","url":"u1","isDraft":false,"publishedAt":"2026-12-13T12:00:00Z"}]}}}}"#, stderr: "") }
        #expect(gh.releases(owner: "acme", name: "shop") == [GitHubRelease(tag: "v1", url: "u1", at: 1_797_163_200_000)])
    }

    @Test func parsesDraftAndNoRepo() {
        #expect(parsePrResponse(json(GhFixtures.draftNoChecks))[6] == PrStatus(number: 6, state: .draft, ci: .none, review: .none))
        #expect(parsePrResponse(json(GhFixtures.noRepo)).isEmpty)
    }

    @Test func rollsUpCiAndReview() {
        let r = parsePrResponse(json(GhFixtures.openStates))
        #expect(r[1] == PrStatus(number: 1, state: .open, ci: .passing, review: .approved))
        #expect(r[2] == PrStatus(number: 2, state: .open, ci: .failing, review: .changesRequested))
        #expect(r[3] == PrStatus(number: 3, state: .open, ci: .pending, review: .reviewRequired))
        #expect(r[4] == PrStatus(number: 4, state: .closed, ci: .failing, review: .none), "ERROR counts as failing")
        #expect(r[5] == PrStatus(number: 5, state: .open, ci: .none, review: .none), "no commits: no checks")
    }

    @Test func summaryText() {
        #expect(prSummaryText(PrStatus(number: 1, state: .open, ci: .passing, review: .approved)) == "Open · checks passing · approved")
        #expect(prSummaryText(PrStatus(number: 2, state: .draft, ci: .pending, review: .reviewRequired)) == "Draft · checks pending · review required")
        #expect(prSummaryText(PrStatus(number: 3, state: .open, ci: .failing, review: .changesRequested)) == "Open · checks failing · changes requested")
        #expect(prSummaryText(PrStatus(number: 4, state: .merged, ci: .failing, review: .approved)) == "Merged", "final states say only that")
        #expect(prSummaryText(PrStatus(number: 5, state: .closed)) == "Closed")
    }

    @Test func cacheAsksOnlyWhatIsDue() {
        let a = PrRef(owner: "acme", name: "web-shop", number: 1), b = PrRef(owner: "Acme", name: "web-shop", number: 2)
        let c = PrRef(owner: "acme", name: "api", number: 9)
        var cache = PrCache()
        let first = cache.due([a, b, c], now: 0)
        #expect(first.count == 2, "one query per repository")
        #expect(first.first { $0.name == "web-shop" }?.numbers == [1, 2])
        cache.store(owner: "acme", name: "web-shop", asked: [1, 2],
                    answer: [1: PrStatus(number: 1, state: .merged), 2: PrStatus(number: 2, state: .open)], at: 0)
        cache.store(owner: "acme", name: "api", asked: [9], answer: [:], at: 0)
        #expect(cache.due([a, b, c], now: 30_000).isEmpty, "nothing is asked twice within 60 s")
        let later = cache.due([a, b, c], now: 61_000)
        #expect(later.map(\.numbers).sorted { $0[0] < $1[0] } == [[2], [9]], "open and missing again; merged never")
        #expect(cache.due([a], now: 10 * 3_600_000).isEmpty, "merged stays for the session")
        #expect(cache.status(BoardPr(number: 1, url: "https://github.com/ACME/web-shop/pull/1"))?.state == .merged)
    }

    @Test func clientReadsStdoutWhateverTheExitStatus() {
        let seen = LockedBox<[[String]]>([])
        let gh = GitHubClient(fake: { args in
            seen.mutate { $0.append(args) }
            if args.first == "auth" { return ShellResult(status: 0, stdout: "", stderr: "Logged in") }
            return ShellResult(status: 1, stdout: GhFixtures.mergedAndMissing, stderr: "gh: Could not resolve")
        })
        #expect(gh.unavailableReason() == nil)
        let r = gh.fetch(owner: "acme", name: "shop", numbers: [53, 54, 9999])
        #expect(r?.count == 2 && r?[54]?.state == .merged)
        #expect(seen.value.last?.prefix(3) == ["api", "graphql", "-f"])
        #expect(seen.value.last?[3].hasPrefix("query=query { repository(owner: \"acme\", name: \"shop\")") == true)
    }

    @Test func clientReportsMissingOrSignedOutGh() {
        let out = GitHubClient(fake: { _ in ShellResult(status: 1, stdout: "", stderr: "You are not logged into any GitHub hosts.") })
        #expect(out.unavailableReason()?.contains("not signed in") == true)
        #expect(out.fetch(owner: "a", name: "b", numbers: [1]) == nil, "no JSON: no answer, not an empty one")
        #expect(GitHubClient(path: nil).unavailableReason()?.contains("gh not found") == true)
    }

    @Test func workspacePrsFromLinkedPrAndLinkedItems() {
        let w = json("""
        {"linkedPR":{"number":7,"state":"merged","url":"https://github.com/acme/shop/pull/7"},
         "linkedItems":[{"type":"pr","number":7,"url":"https://github.com/acme/shop/pull/7"},
                        {"type":"issue","number":3,"url":"https://github.com/acme/shop/issues/3"},
                        {"type":"pr","number":8,"url":"https://github.com/acme/shop/pull/8"}]}
        """)
        #expect(prsOf(w).map(\.number) == [7, 8])
        #expect(prsOf(json(#"{"linkedPR":null,"linkedItems":[]}"#)).isEmpty)
        // Linked by number only (Orca has not looked it up yet): the URL comes from the GitHub remote, else none.
        let bare = json(#"{"linkedPR":{"number":16,"state":"unknown"},"linkedItems":[{"provider":"github","type":"pr","number":16}]}"#)
        #expect(prsOf(bare, remote: "github.com/acme/shop") == [BoardPr(number: 16, url: "https://github.com/acme/shop/pull/16")])
        #expect(prsOf(bare, remote: "git.example.com/scm/tw/x").isEmpty)
        #expect(prsOf(bare).isEmpty)
    }

    @Test func demoHasEveryState() {
        let s = fixtureSnapshot(), c = demoPrStatuses()
        let states = Set(s.workspaces.flatMap(\.prs).compactMap { c.status($0)?.state })
        #expect(states == [.open, .draft, .merged])
        #expect(prRefs(s.workspaces).count == 11, "10, plus search-filters' #61 (0.7.0, for the Runs view's review)")
    }
}

final class LockedBox<T>: @unchecked Sendable {
    private var v: T
    private let lock = NSLock()
    init(_ v: T) { self.v = v }
    var value: T { lock.lock(); defer { lock.unlock() }; return v }
    func mutate(_ f: (inout T) -> Void) { lock.lock(); f(&v); lock.unlock() }
}
