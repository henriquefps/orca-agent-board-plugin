import Foundation

// Pull request status from GitHub, through `gh api graphql`: one query per repository for every PR number the
// board needs, cached (open and draft PRs for 60 s, merged and closed ones for the whole session).

public enum PrState: String, Sendable, Equatable { case open, draft, merged, closed
    /// Merged and closed PRs no longer change.
    public var isFinal: Bool { self == .merged || self == .closed }
}
public enum CiRollup: String, Sendable, Equatable { case passing, failing, pending, none }
public enum ReviewState: String, Sendable, Equatable { case approved, changesRequested, reviewRequired, none }

public struct PrStatus: Sendable, Equatable {
    public var number: Int
    public var state: PrState
    public var ci: CiRollup
    public var review: ReviewState
    /// When it was merged (ms), when GitHub said.
    public var mergedAt: Int64?
    public init(number: Int, state: PrState, ci: CiRollup = .none, review: ReviewState = .none, mergedAt: Int64? = nil) {
        self.number = number; self.state = state; self.ci = ci; self.review = review; self.mergedAt = mergedAt
    }
}

/// One published GitHub release.
public struct GitHubRelease: Sendable, Equatable {
    public var tag: String, url: String, at: Int64
    public init(tag: String, url: String, at: Int64) { self.tag = tag; self.url = url; self.at = at }
}

/// `2026-12-23T19:52:12Z` as epoch ms, or nil.
func githubTime(_ s: String) -> Int64? { ISO8601DateFormatter().date(from: s).map { Int64($0.timeIntervalSince1970 * 1000) } }

/// `owner/name#number` of a github.com pull request URL.
public struct PrRef: Hashable, Sendable, Comparable {
    public var owner: String, name: String, number: Int
    public init(owner: String, name: String, number: Int) { self.owner = owner; self.name = name; self.number = number }
    /// Owner and name lower-cased: GitHub treats them case-insensitively, the cache should too.
    public var repoKey: String { "\(owner.lowercased())/\(name.lowercased())" }
    public var key: String { "\(repoKey)#\(number)" }
    public static func < (a: PrRef, b: PrRef) -> Bool { a.key < b.key }

    /// `https://github.com/<owner>/<name>/pull/<n>` (extra path, query or fragment allowed); nil for anything else,
    /// including other forges and GitHub Enterprise hosts.
    public init?(url: String) {
        guard let u = URL(string: url.trimmingCharacters(in: .whitespaces)), let host = u.host?.lowercased(),
              host == "github.com" || host == "www.github.com" else { return nil }
        let parts = u.path.split(separator: "/").map(String.init)
        guard parts.count >= 4, parts[2] == "pull", let n = Int(parts[3]), n > 0,
              !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        self.init(owner: parts[0], name: parts[1], number: n)
    }
}

extension BoardPr { public var ref: PrRef? { PrRef(url: url) } }

// MARK: GraphQL

/// Most PRs one query asks for (GitHub's node limits are far above this; it keeps a query small).
public let PR_QUERY_CHUNK = 40

/// One query for `numbers` of one repository, each PR under the alias `p<number>`.
public func prQuery(owner: String, name: String, numbers: [Int]) -> String {
    let fields = "number state isDraft mergedAt reviewDecision commits(last: 1) { nodes { commit { statusCheckRollup { state } } } }"
    let prs = Set(numbers).sorted().map { "p\($0): pullRequest(number: \($0)) { \(fields) }" }.joined(separator: " ")
    return "query { repository(owner: \(gqlString(owner)), name: \(gqlString(name))) { \(prs) } }"
}

private func gqlString(_ s: String) -> String {
    "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
}

/// The PRs of one `prQuery` answer. GitHub answers what it can: a PR that does not exist is null (with an entry in
/// `errors`) and is left out; the rest still count. A repository it cannot see answers nothing.
public func parsePrResponse(_ j: JSON) -> [Int: PrStatus] {
    var out: [Int: PrStatus] = [:]
    for (_, v) in j["data"]["repository"].object {
        let p = JSON(v)
        let n = Int(p["number"].int)
        guard n > 0, let s = prStatus(p) else { continue }
        out[n] = s
    }
    return out
}

/// One `pullRequest` node.
public func prStatus(_ p: JSON) -> PrStatus? {
    let n = Int(p["number"].int)
    let state: PrState
    switch p["state"].string.uppercased() {
    case "MERGED": state = .merged
    case "CLOSED": state = .closed
    case "OPEN": state = p["isDraft"].isTrue ? .draft : .open
    default: return nil
    }
    let ci: CiRollup
    switch p["commits"]["nodes"].array.first?["commit"]["statusCheckRollup"]["state"].string.uppercased() ?? "" {
    case "SUCCESS": ci = .passing
    case "FAILURE", "ERROR": ci = .failing
    case "PENDING", "EXPECTED": ci = .pending
    default: ci = .none
    }
    let review: ReviewState
    switch p["reviewDecision"].string.uppercased() {
    case "APPROVED": review = .approved
    case "CHANGES_REQUESTED": review = .changesRequested
    case "REVIEW_REQUIRED": review = .reviewRequired
    default: review = .none
    }
    return PrStatus(number: n, state: state, ci: ci, review: review, mergedAt: githubTime(p["mergedAt"].string))
}

// MARK: Text

public func prStateText(_ s: PrState) -> String {
    switch s { case .open: L("Open"); case .draft: L("Draft"); case .merged: L("Merged"); case .closed: L("Closed") }
}

/// "Open · checks passing · approved". Merged and closed PRs say only that: checks and reviews no longer matter.
public func prSummaryText(_ s: PrStatus) -> String {
    var parts = [prStateText(s.state)]
    if !s.state.isFinal {
        switch s.ci {
        case .passing: parts.append(L("checks passing"))
        case .failing: parts.append(L("checks failing"))
        case .pending: parts.append(L("checks pending"))
        case .none: break
        }
        switch s.review {
        case .approved: parts.append(L("approved"))
        case .changesRequested: parts.append(L("changes requested"))
        case .reviewRequired: parts.append(L("review required"))
        case .none: break
        }
    }
    return parts.joined(separator: " · ")
}

// MARK: Cache

public let PR_MAX_AGE_MS: Int64 = 60_000

/// What `gh` said about each PR and when. Merged and closed PRs are never asked again; open and draft ones once
/// they are older than `PR_MAX_AGE_MS`.
public struct PrCache: Sendable, Equatable {
    public private(set) var entries: [String: (status: PrStatus, at: Int64)] = [:]
    /// PRs asked for that GitHub did not answer (deleted, no access): asked again on the open-PR schedule.
    public private(set) var missing: [String: Int64] = [:]
    public init() {}

    public static func == (a: PrCache, b: PrCache) -> Bool {
        a.missing == b.missing && a.entries.count == b.entries.count
            && a.entries.allSatisfy { k, v in b.entries[k].map { $0.status == v.status && $0.at == v.at } ?? false }
    }

    public func status(_ r: PrRef) -> PrStatus? { entries[r.key]?.status }
    public func status(_ pr: BoardPr) -> PrStatus? { pr.ref.flatMap(status) }

    /// The PRs among `refs` to ask for now, by repository (`owner`, `name`), numbers sorted.
    public func due(_ refs: [PrRef], now: Int64, maxAge: Int64 = PR_MAX_AGE_MS) -> [(owner: String, name: String, numbers: [Int])] {
        var byRepo: [String: (owner: String, name: String, numbers: Set<Int>)] = [:]
        for r in refs {
            if let e = entries[r.key], e.status.state.isFinal || now - e.at < maxAge { continue }
            if let m = missing[r.key], now - m < maxAge { continue }
            byRepo[r.repoKey, default: (r.owner, r.name, [])].numbers.insert(r.number)
        }
        return byRepo.keys.sorted().map { k in let v = byRepo[k]!; return (v.owner, v.name, v.numbers.sorted()) }
    }

    /// Records one repository's answer for the `asked` numbers.
    public mutating func store(owner: String, name: String, asked: [Int], answer: [Int: PrStatus], at now: Int64) {
        for n in asked {
            let key = PrRef(owner: owner, name: name, number: n).key
            if let s = answer[n] { entries[key] = (s, now); missing[key] = nil } else { missing[key] = now }
        }
    }
}

/// Every github.com PR linked to `workspaces`, once each, sorted.
public func prRefs(_ workspaces: [BoardWorkspace]) -> [PrRef] {
    Array(Set(workspaces.flatMap { $0.prs.compactMap(\.ref) })).sorted()
}

// MARK: gh

/// Where `gh` usually is (an app started from Finder does not see the shell's PATH).
public let GH_PATHS = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"]

/// `gh` as the app uses it: `auth status` once, then `api graphql` per repository. `fake` replaces the process in tests.
public final class GitHubClient: @unchecked Sendable {
    public typealias Fake = @Sendable ([String]) -> ShellResult
    private let path: String?
    private let fake: Fake?
    public init(path: String? = Shell.find(GH_PATHS)) { self.path = path; self.fake = nil }
    public init(fake: @escaping Fake) { self.path = "gh"; self.fake = fake }

    private func gh(_ args: [String], timeout: TimeInterval) -> ShellResult {
        if let fake { return fake(args) }
        guard let path else { return ShellResult(status: -1, stdout: "", stderr: "gh not found") }
        return Shell.run(path, args, timeout: timeout)
    }

    /// nil when `gh` is installed and signed in to github.com; else why not.
    public func unavailableReason() -> String? {
        if fake == nil && path == nil { return "gh not found in \(GH_PATHS.joined(separator: ", "))" }
        let r = gh(["auth", "status", "--hostname", "github.com"], timeout: 15)
        return r.ok ? nil : "gh is not signed in to github.com: \((r.stderr + r.stdout).trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))"
    }

    /// One repository's PRs. `gh` exits non-zero when any PR is missing but still prints what GitHub answered,
    /// so the answer is read whatever the exit status; nil only when there is no JSON at all.
    public func fetch(owner: String, name: String, numbers: [Int]) -> [Int: PrStatus]? {
        var out: [Int: PrStatus] = [:]
        var any = false
        for chunk in stride(from: 0, to: numbers.count, by: PR_QUERY_CHUNK).map({ Array(numbers[$0..<min($0 + PR_QUERY_CHUNK, numbers.count)]) }) {
            let r = gh(["api", "graphql", "-f", "query=\(prQuery(owner: owner, name: name, numbers: chunk))"], timeout: 20)
            guard let j = JSON.parse(Data(r.stdout.utf8)), !j["data"].isNull || !j["errors"].isNull else { continue }
            any = true
            out.merge(parsePrResponse(j)) { a, _ in a }
        }
        return any ? out : nil
    }

    /// A repository's newest published releases, newest first; nil when GitHub did not answer.
    public func releases(owner: String, name: String) -> [GitHubRelease]? {
        let q = "query { repository(owner: \(gqlString(owner)), name: \(gqlString(name))) { releases(first: 20, orderBy: {field: CREATED_AT, direction: DESC}) { nodes { tagName url isDraft publishedAt } } } }"
        guard let j = JSON.parse(Data(gh(["api", "graphql", "-f", "query=\(q)"], timeout: 20).stdout.utf8)), !j["data"]["repository"].isNull else { return nil }
        return j["data"]["repository"]["releases"]["nodes"].array.compactMap { r in
            guard !r["isDraft"].isTrue, let at = githubTime(r["publishedAt"].string) else { return nil }
            return GitHubRelease(tag: r["tagName"].string, url: r["url"].string, at: at)
        }
    }
}
