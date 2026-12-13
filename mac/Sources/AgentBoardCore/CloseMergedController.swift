import Foundation

// "Close merged worktrees" as both apps run it (M6): the uncommitted check of the candidates (at most once a minute
// each), the confirmation's rows, and the run that removes only the confirmed, still eligible worktrees, one at a
// time. The rules are in CloseMerged.swift; each app draws the confirmation and runs `orca worktree rm`.

/// The confirmation, when open: its rows and whether it came from one workspace ("Close worktree…").
public struct CloseSheetRequest: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public var rows: [CloseRow]
    public var single: Bool
    public init(rows: [CloseRow], single: Bool) { self.rows = rows; self.single = single }
}

/// One "Close" run: the confirmed ids in order, the one being removed, and what happened to each.
public struct ClosingRun: Equatable, Sendable {
    public var ids: [String]
    public var current: String?
    public var outcomes: [String: CloseOutcome] = [:]
    public var finished = false
    public init(ids: [String]) { self.ids = ids }
    public var summary: String {
        let v = outcomes.values
        return closeSummaryText(closed: v.filter { $0 == .closed }.count,
                                skipped: v.filter { if case .skipped = $0 { true } else { false } }.count,
                                failed: v.filter { if case .failed = $0 { true } else { false } }.count)
    }

    /// The footer line while it runs.
    public func progressText(_ rows: [CloseRow]) -> String {
        if let id = current, let r = rows.first(where: { $0.id == id }) {
            return L("Closing %@ (%d of %d)…", r.ws.name, outcomes.count + 1, ids.count)
        }
        return L("Checking again for uncommitted changes…")
    }
}

@MainActor
public final class CloseMergedController {
    /// The uncommitted check of the close candidates, by workspace id.
    public private(set) var dirty: [String: DirtyState] = [:]
    private var dirtyAt: [String: Int64] = [:]
    public private(set) var checking = false
    /// The confirmation, when open (the app may clear it: Cancel, Done).
    public var sheet: CloseSheetRequest? { didSet { if sheet != oldValue { onChange() } } }
    public private(set) var run: ClosingRun?

    let demo: Bool
    /// The board's snapshot and pull request states now.
    public var snapshot: () -> BoardSnapshot
    public var status: (BoardPr) -> PrStatus?
    /// Reads Orca again (before removing, and after).
    public var refresh: () async -> Void
    /// Removes one worktree: the app runs `removeArgs(w)` through the Orca CLI (demo data pretends).
    public var remove: (BoardWorkspace) async -> CloseOutcome
    public var say: (BoardToast) -> Void
    public var onChange: () -> Void
    /// The uncommitted check (tests replace it).
    public var check: @Sendable ([BoardWorkspace]) -> [String: DirtyState] = { DirtyChecker().check($0) }

    public init(demo: Bool, snapshot: @escaping () -> BoardSnapshot, status: @escaping (BoardPr) -> PrStatus?,
                refresh: @escaping () async -> Void, remove: @escaping (BoardWorkspace) async -> CloseOutcome,
                say: @escaping (BoardToast) -> Void, onChange: @escaping () -> Void = {}) {
        self.demo = demo; self.snapshot = snapshot; self.status = status; self.refresh = refresh
        self.remove = remove; self.say = say; self.onChange = onChange
    }

    static var clock: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    /// Eligible worktrees and the ones that can't be verified.
    public var rows: [CloseRow] { closeRows(snapshot(), status: status, dirty: dirty) }
    public var closableCount: Int { rows.filter(\.eligible).count }
    public func row(_ workspaceId: String) -> CloseRow? { rows.first { $0.id == workspaceId } }
    /// A run is going on (the confirmation can't be dismissed).
    public var running: Bool { run != nil && run?.finished != true }

    /// Runs the uncommitted check for close candidates not checked in the last minute (or `only`, now).
    public func refreshDirty(only: [String]? = nil) async {
        if demo { setDirty(demoDirtyStates(snapshot())); return }
        if checking && only == nil { return }
        checking = true
        defer { checking = false }
        let now = Self.clock
        let cands = snapshot().workspaces.filter { w in
            if let only { return only.contains(w.id) }
            return isCloseCandidate(w, status: status) && now - (dirtyAt[w.id] ?? 0) >= 60_000
        }
        if cands.isEmpty { return }
        let check = self.check
        let result = await Task.detached { check(cands) }.value
        var d = dirty
        for (id, st) in result { d[id] = st; dirtyAt[id] = now }
        setDirty(d)
    }

    private func setDirty(_ d: [String: DirtyState]) {
        if d != dirty { dirty = d; onChange() }
    }

    /// Opens the confirmation: every row, or only `only` (a workspace's "Close worktree…"). The candidates are checked
    /// again first, so it never offers a worktree on an old answer. False (and a toast) when there is nothing to close.
    @discardableResult
    public func open(only: String? = nil) async -> Bool {
        let ids = rows.map(\.id).filter { only == nil || $0 == only }
        await refreshDirty(only: ids)
        let rows = self.rows.filter { only == nil || $0.id == only }
        guard !rows.isEmpty else { say(BoardToast(L("No merged worktree to close."), .info)); return false }
        run = nil
        sheet = CloseSheetRequest(rows: rows, single: only != nil)
        onChange()
        return true
    }

    /// Closes the confirmation (not while a run goes on).
    public func dismiss() {
        guard !running else { return }
        sheet = nil
        run = nil
        onChange()
    }

    /// Removes the confirmed worktrees, one at a time. Before any removal it reads Orca and runs the uncommitted check
    /// again, and removes only confirmed ids that are still eligible; nothing outside `ids` is ever touched.
    public func confirm(_ ids: [String]) async {
        guard !running, !ids.isEmpty else { return }
        var r = ClosingRun(ids: ids)
        set(r)
        if !demo { await refresh() }
        await refreshDirty(only: ids)
        let check = recheck(confirmed: ids, snapshot(), status: status, dirty: dirty)
        for (id, why) in check.skipped { r.outcomes[id] = .skipped(why) }
        set(r)
        for w in check.go {
            r.current = w.id
            set(r)
            r.outcomes[w.id] = await remove(w)
            if r.outcomes[w.id] == .closed { dirty[w.id] = nil; dirtyAt[w.id] = nil }
            set(r)
        }
        r.current = nil
        r.finished = true
        set(r)
        let n = r.outcomes.values.filter { $0 == .closed }.count
        say(BoardToast(r.summary, n == ids.count ? .success : .warning))
        await refresh()
    }

    private func set(_ r: ClosingRun) { run = r; onChange() }
}

extension CloseRow {
    /// "web-shop / checkout": the project's name (else the repo) and the workspace.
    public func title(_ snap: BoardSnapshot) -> String {
        "\(snap.projects[ws.project].flatMap { $0.isEmpty ? nil : $0 } ?? ws.repo) / \(ws.name)"
    }
}
